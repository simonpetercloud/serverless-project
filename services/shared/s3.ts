import { S3Client } from "@aws-sdk/client-s3";

// Shared S3 client used to sign upload URLs and read PDFs in the text extractor.
export const s3Client = new S3Client({});
