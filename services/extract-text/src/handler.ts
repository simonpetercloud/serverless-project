// Workflow step: read text from an uploaded claim document.
// PDF mode reads embedded text locally. Textract mode calls the AWS service.

import { GetObjectCommand } from "@aws-sdk/client-s3";
import { DetectDocumentTextCommand } from "@aws-sdk/client-textract";
import { extractText, getDocumentProxy } from "unpdf";
import { s3Client } from "../../shared/s3";
import { textractClient } from "../../shared/textract";

// What the workflow passes in (see the ExtractText state in the workflow file).
interface ExtractEvent {
  bucket: string;
  key: string;
  contentType?: string;
}

// The workflow's Catch rule looks for this error NAME and turns it into
// "rejected / document_unreadable".
function unreadableDocumentError(): Error {
  const error = new Error("The document is not a readable text PDF.");
  error.name = "UnsupportedDocumentException";
  return error;
}

// Return only useful non-empty lines; never log extracted text because it can
// contain personal information.
export const handler = async (event: ExtractEvent): Promise<{ lines: string[] }> => {
  const extractionMode = process.env.TEXT_EXTRACTION_MODE ?? "pdf";

  if (extractionMode === "textract") {
    const response = await textractClient.send(
      new DetectDocumentTextCommand({
        Document: { S3Object: { Bucket: event.bucket, Name: event.key } },
      }),
    );

    const lines = (response.Blocks ?? [])
      .filter((block) => block.BlockType === "LINE" && block.Text)
      .map((block) => block.Text as string);
    return { lines };
  }

  if (extractionMode !== "pdf" || event.contentType !== "application/pdf") {
    throw unreadableDocumentError();
  }

  // The free-tier mode supports PDFs that already contain selectable text. It
  // does not perform OCR on scanned PDFs or image uploads.
  //
  // It uses "unpdf", a PDF reader packaged for serverless: pure JavaScript, no
  // native add-ons and no separate worker file, so it bundles into the single
  // index.js that esbuild produces. (The previous library, pdf-parse, needs a
  // native canvas add-on that is not in the Lambda zip, and crashed at startup
  // once bundled.)
  const object = await s3Client.send(new GetObjectCommand({ Bucket: event.bucket, Key: event.key }));
  if (!object.Body) throw new Error("S3 returned an empty document body.");
  const data = await object.Body.transformToByteArray();

  try {
    // The PDF reader takes ownership of the memory it is given, so hand it a copy.
    const pdf = await getDocumentProxy(new Uint8Array(data));
    const { text } = await extractText(pdf, { mergePages: true }); // all pages as one string
    const lines = text
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean);

    if (lines.length === 0) throw unreadableDocumentError();
    return { lines };
  } catch {
    // Invalid, password-protected, and scanned PDFs all become the workflow's
    // normal document_unreadable rejection without exposing parser details.
    throw unreadableDocumentError();
  }
};
