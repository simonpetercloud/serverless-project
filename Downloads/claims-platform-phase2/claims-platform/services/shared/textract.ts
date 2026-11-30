import { TextractClient } from "@aws-sdk/client-textract";

// One Textract client (Textract is AWS's document text-reading service),
// created once and reused.
export const textractClient = new TextractClient({});
