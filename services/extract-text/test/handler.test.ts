// Unit tests for both text-extraction modes.
// AWS (S3 and Textract) is replaced by mocks. In pdf mode the PDF reader is the
// REAL library, run on real PDF bytes, so these tests prove the text comes out.
import { GetObjectCommand } from "@aws-sdk/client-s3";
import { DetectDocumentTextCommand } from "@aws-sdk/client-textract";
import { mockClient } from "aws-sdk-client-mock";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { s3Client } from "../../shared/s3";
import { textractClient } from "../../shared/textract";
import { handler } from "../src/handler";
import { makePdf } from "./make-pdf";

const s3Mock = mockClient(s3Client);
const textractMock = mockClient(textractClient);

// Pretend S3 returned this file. The real SDK returns a stream with a
// transformToByteArray() method, so the fake provides just that.
function s3Returns(bytes: Uint8Array) {
  s3Mock.on(GetObjectCommand).resolves({
    Body: { transformToByteArray: async () => bytes } as never,
  });
}

beforeEach(() => {
  s3Mock.reset();
  textractMock.reset();
});

afterEach(() => {
  delete process.env.TEXT_EXTRACTION_MODE;
});

describe("extract-text: pdf mode (default, free)", () => {
  const pdfEvent = { bucket: "b", key: "uploads/c1/doc.pdf", contentType: "application/pdf" };

  it("reads the typed text lines out of a PDF", async () => {
    s3Returns(makePdf(["REPAIR ESTIMATE", "Policy Number: POL-1001", "Total: NGN 250,000"]));

    const result = await handler(pdfEvent);

    expect(result.lines).toEqual(["REPAIR ESTIMATE", "Policy Number: POL-1001", "Total: NGN 250,000"]);
    expect(textractMock.calls()).toHaveLength(0); // Textract is never called in this mode
  });

  it("rejects a file that is not a PDF with the error name the workflow catches", async () => {
    s3Returns(new Uint8Array(Buffer.from("this is not a pdf, just garbage bytes")));
    await expect(handler(pdfEvent)).rejects.toMatchObject({ name: "UnsupportedDocumentException" });
  });

  it("rejects a damaged PDF (right header, broken inside)", async () => {
    s3Returns(new Uint8Array(Buffer.from("%PDF-1.4\nthis is broken inside")));
    await expect(handler(pdfEvent)).rejects.toMatchObject({ name: "UnsupportedDocumentException" });
  });

  it("rejects a PDF with no text (like a scan)", async () => {
    s3Returns(makePdf([]));
    await expect(handler(pdfEvent)).rejects.toMatchObject({ name: "UnsupportedDocumentException" });
  });

  it("rejects an image upload without downloading it", async () => {
    await expect(handler({ ...pdfEvent, contentType: "image/png" })).rejects.toMatchObject({
      name: "UnsupportedDocumentException",
    });
    expect(s3Mock.calls()).toHaveLength(0);
  });
});

describe("extract-text: textract mode", () => {
  beforeEach(() => {
    process.env.TEXT_EXTRACTION_MODE = "textract";
  });

  it("returns only LINE blocks as plain text", async () => {
    // A pretend Textract response containing several kinds of block.
    textractMock.on(DetectDocumentTextCommand).resolves({
      Blocks: [
        { BlockType: "PAGE" },
        { BlockType: "LINE", Text: "Policy Number: POL-1001" },
        { BlockType: "WORD", Text: "Policy" }, // individual words are ignored
        { BlockType: "LINE", Text: "Estimated repair cost: NGN 250,000" },
      ],
    });

    const result = await handler({ bucket: "b", key: "uploads/c1/doc.pdf" });
    expect(result.lines).toEqual(["Policy Number: POL-1001", "Estimated repair cost: NGN 250,000"]);
    expect(s3Mock.calls()).toHaveLength(0); // the file is not downloaded in this mode
  });

  it("returns an empty list when nothing was read", async () => {
    textractMock.on(DetectDocumentTextCommand).resolves({ Blocks: [] });
    const result = await handler({ bucket: "b", key: "k" });
    expect(result.lines).toEqual([]);
  });

  it("lets Textract errors propagate so the workflow can catch them by name", async () => {
    const err = new Error("bad document");
    err.name = "UnsupportedDocumentException"; // the name the workflow's Catch looks for
    textractMock.on(DetectDocumentTextCommand).rejects(err);

    await expect(handler({ bucket: "b", key: "k" })).rejects.toMatchObject({
      name: "UnsupportedDocumentException",
    });
  });
});
