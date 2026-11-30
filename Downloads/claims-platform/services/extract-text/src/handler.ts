// Workflow step: read the text out of an uploaded document with Textract.
// Called by the state machine (not by API Gateway).

import { DetectDocumentTextCommand } from "@aws-sdk/client-textract";
import { textractClient } from "../../shared/textract";

// What the workflow passes in (see the ExtractText state in the workflow file).
interface ExtractEvent {
  bucket: string;
  key: string;
}

// Returns only the text lines. The full Textract response includes shape data
// for every word and can exceed Step Functions' 256 KB payload limit, and the
// text is all the next step needs.
//
// Never log the extracted text: it can contain personal data.
//
// If Textract can't read the file (corrupt, unsupported, multi-page PDF) it
// throws an error such as "UnsupportedDocumentException". We deliberately let
// it escape: the workflow catches errors BY NAME and rejects the claim.
export const handler = async (event: ExtractEvent): Promise<{ lines: string[] }> => {
  const response = await textractClient.send(
    new DetectDocumentTextCommand({
      // Textract reads the file straight from S3 using this Lambda's permissions.
      Document: { S3Object: { Bucket: event.bucket, Name: event.key } },
    }),
  );

  // Textract returns "blocks" of several kinds (PAGE, LINE, WORD). Keep only
  // LINE blocks, which are whole lines of text, and extract their text.
  const lines = (response.Blocks ?? [])
    .filter((block) => block.BlockType === "LINE" && block.Text)
    .map((block) => block.Text as string);

  return { lines };
};
