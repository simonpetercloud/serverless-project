// Unit tests for Textract mode. Textract is replaced by a mock.
import { DetectDocumentTextCommand } from "@aws-sdk/client-textract";
import { mockClient } from "aws-sdk-client-mock";
import { beforeEach, describe, expect, it } from "vitest";
import { textractClient } from "../../shared/textract";
import { handler } from "../src/handler";

const textractMock = mockClient(textractClient);

beforeEach(() => {
  process.env.TEXT_EXTRACTION_MODE = "textract";
  textractMock.reset();
});

describe("extract-text", () => {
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
