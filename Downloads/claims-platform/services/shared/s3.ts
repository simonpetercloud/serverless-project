import { S3Client } from "@aws-sdk/client-s3";

// One S3 client, reused across requests. It is only used to SIGN the upload URL
// in create-claim; the file itself never passes through our code.
export const s3Client = new S3Client({});
