// Generates small, text-based synthetic PDFs for testing the workflow, with no
// libraries needed. Usage: node scripts/make-test-pdfs.mjs
//
// A PDF is a text file with a strict structure: numbered "objects" (the page,
// the font, the text...) followed by a table (xref) that records the byte
// position of each object. This script builds that by hand.
import { mkdirSync, writeFileSync } from "node:fs";

// Builds a one-page PDF where each string in `lines` is a line of text.
function makePdf(lines) {
  // Brackets and backslashes have a special meaning in PDF text, so escape them.
  const esc = (s) => s.replace(/\\/g, "\\\\").replace(/\(/g, "\\(").replace(/\)/g, "\\)");

  // PDF drawing commands: "Td" moves the cursor (here 34 points down per line),
  // and "Tj" draws a piece of text.
  const text = lines.map((l, i) => `${i === 0 ? "" : "0 -34 Td "}(${esc(l)}) Tj`).join("\n");
  // BT ... ET wraps text. "/F1 22 Tf" = font F1 at 22 points. "72 740 Td" = start near the top-left.
  const stream = `BT\n/F1 22 Tf\n72 740 Td\n${text}\nET`;

  // The five objects every simple one-page PDF needs.
  const objects = [
    "<< /Type /Catalog /Pages 2 0 R >>", // 1: the document root
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>", // 2: the list of pages (just one)
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>", // 3: the page (US Letter size)
    `<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}\nendstream`, // 4: what to draw on the page
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>", // 5: the font
  ];

  // Write the objects, remembering where each one starts (its byte "offset").
  let pdf = "%PDF-1.4\n";
  const offsets = [];
  objects.forEach((body, i) => {
    offsets.push(Buffer.byteLength(pdf));
    pdf += `${i + 1} 0 obj\n${body}\nendobj\n`;
  });

  // The cross-reference table lets a reader jump straight to any object.
  const xrefStart = Buffer.byteLength(pdf);
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  offsets.forEach((o) => (pdf += `${String(o).padStart(10, "0")} 00000 n \n`));
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefStart}\n%%EOF\n`;
  return Buffer.from(pdf, "latin1");
}

// Output folder: scripts/sample-docs/
const dir = new URL("./sample-docs/", import.meta.url);
mkdirSync(dir, { recursive: true });

// 1. A normal repair estimate that DOES contain the policy number.
writeFileSync(
  new URL("valid.pdf", dir),
  makePdf([
    "MOTOR INSURANCE REPAIR ESTIMATE",
    "Policy Number: POL-1001",
    "Vehicle: Toyota Corolla 2018",
    "Incident Date: 2026-06-15",
    "Estimated repair cost: NGN 250,000",
    "SYNTHETIC TEST DOCUMENT - NOT REAL",
  ]),
);

// 2. The same document with the policy number line left out.
//    The workflow should send this to manual review.
writeFileSync(
  new URL("missing-policy.pdf", dir),
  makePdf([
    "MOTOR INSURANCE REPAIR ESTIMATE",
    "Vehicle: Toyota Corolla 2018",
    "Incident Date: 2026-06-15",
    "Estimated repair cost: NGN 250,000",
    "SYNTHETIC TEST DOCUMENT - NOT REAL",
  ]),
);

// 3. Not a real PDF at all. Textract should refuse it, and the workflow should
//    reject the claim as "document_unreadable".
writeFileSync(new URL("corrupt.pdf", dir), Buffer.from("this is not a pdf, just garbage bytes \u0000\u0001\u0002"));

console.log("Wrote valid.pdf, missing-policy.pdf, corrupt.pdf to scripts/sample-docs/");
