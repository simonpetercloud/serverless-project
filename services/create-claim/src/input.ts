// Validates the JSON body of POST /claims. Kept separate from the handler so the
// rules are easy to read and test. Never trust input from the internet: every
// field is checked before anything is saved.

const TEXTRACT_CONTENT_TYPES = ["application/pdf", "image/jpeg", "image/png"] as const;
const PDF_CONTENT_TYPES = ["application/pdf"] as const;

// Policy numbers: letters, digits and hyphens only, 3-30 characters (e.g. POL-1001).
const POLICY_NUMBER = /^[A-Z0-9-]{3,30}$/;

// Dates must look like 2026-06-15.
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;

// Sanity cap so nobody submits an absurd amount.
const MAX_AMOUNT = 1_000_000_000;

// The cleaned-up, validated input.
export interface ClaimInput {
  fileName: string;
  contentType: string;
  policyNumber: string;
  incidentDate: string;
  amount: number;
}

// Either { ok: true, value } or { ok: false, message }. This avoids using
// exceptions for ordinary "the user typed something wrong" cases.
export type ParseResult = { ok: true; value: ClaimInput } | { ok: false; message: string };

// True only for dates that really exist. The pattern alone would accept
// 2026-02-31, so we build the date and check that it round-trips unchanged.
function isRealDate(value: string): boolean {
  if (!ISO_DATE.test(value)) return false;
  const d = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === value;
}

// "today" is a parameter (defaulting to now) so tests can control the date.
export function parseClaimInput(
  body: Record<string, unknown>,
  today = new Date(),
  textExtractionMode = "pdf",
): ParseResult {
  // PDF mode accepts text PDFs. Textract mode also accepts image uploads.
  const contentType = typeof body.contentType === "string" ? body.contentType : "application/pdf";
  const allowedContentTypes = textExtractionMode === "textract" ? TEXTRACT_CONTENT_TYPES : PDF_CONTENT_TYPES;
  if (!(allowedContentTypes as readonly string[]).includes(contentType)) {
    return { ok: false, message: `contentType must be one of: ${allowedContentTypes.join(", ")}` };
  }

  // Policy number: trimmed and upper-cased so "pol-1001 " matches "POL-1001".
  const policyNumber = typeof body.policyNumber === "string" ? body.policyNumber.trim().toUpperCase() : "";
  if (!POLICY_NUMBER.test(policyNumber)) {
    return { ok: false, message: "policyNumber is required (letters, digits and hyphens, 3-30 characters)" };
  }

  // Incident date: must be real, and can't be in the future.
  // (YYYY-MM-DD strings compare correctly with < and > as plain text.)
  const incidentDate = typeof body.incidentDate === "string" ? body.incidentDate : "";
  if (!isRealDate(incidentDate)) {
    return { ok: false, message: "incidentDate is required in YYYY-MM-DD format" };
  }
  if (incidentDate > today.toISOString().slice(0, 10)) {
    return { ok: false, message: "incidentDate cannot be in the future" };
  }

  // Amount: must be a real positive number (not the text "250000").
  const amount = body.amount;
  if (typeof amount !== "number" || !Number.isFinite(amount) || amount <= 0 || amount > MAX_AMOUNT) {
    return { ok: false, message: "amount must be a positive number" };
  }

  const fileName = typeof body.fileName === "string" ? body.fileName : "document";
  return { ok: true, value: { fileName, contentType, policyNumber, incidentDate, amount } };
}
