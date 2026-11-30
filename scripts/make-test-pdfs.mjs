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

// Every readable sample is fictional and marked as demo data. The claim values
// are chosen to match the synthetic policies in infra/03-variables.tf.
const documents = {
  // Active policy, date in range, document includes the submitted policy number.
  "valid.pdf": [
    "MOTOR INSURANCE CLAIM - DEMO",
    "SYNTHETIC DEMO DATA - NOT A REAL CLAIM",
    "Customer: Alex Sample",
    "Policy Number: POL-1001",
    "Vehicle: Toyota Corolla 2018",
    "Incident Date: 2026-06-15",
    "Incident: Rear-end collision",
    "Repair estimate: approximately NGN 250,000",
  ],

  // Same claim details, but no policy number appears in the uploaded document.
  "missing-policy.pdf": [
    "MOTOR INSURANCE CLAIM - DEMO",
    "SYNTHETIC DEMO DATA - NOT A REAL CLAIM",
    "Customer: Alex Sample",
    "Policy Number: Not shown",
    "Vehicle: Toyota Corolla 2018",
    "Incident Date: 2026-06-15",
    "Incident: Rear-end collision",
    "Repair estimate: approximately NGN 250,000",
  ],

  // Active policy, but the claim amount submitted to the API is over NGN 1m.
  "high-value.pdf": [
    "MOTOR INSURANCE CLAIM - DEMO",
    "SYNTHETIC DEMO DATA - NOT A REAL CLAIM",
    "Customer: Jordan Demo",
    "Policy Number: POL-1001",
    "Vehicle: Honda Accord 2021",
    "Incident Date: 2026-06-15",
    "Incident: Multi-panel collision damage",
    "Repair estimate: approximately NGN 5,000,000",
  ],

  // The document and claim agree, but this policy is not in the seeded table.
  "unknown-policy.pdf": [
    "MOTOR INSURANCE CLAIM - DEMO",
    "SYNTHETIC DEMO DATA - NOT A REAL CLAIM",
    "Customer: Taylor Demo",
    "Policy Number: POL-9999",
    "Vehicle: Honda Civic 2020",
    "Incident Date: 2026-06-15",
    "Incident: Parking lot damage",
    "Repair estimate: approximately NGN 250,000",
  ],

  // POL-1001 is active in 2026, so this 2025 incident falls outside its dates.
  "outside-policy-period.pdf": [
    "MOTOR INSURANCE CLAIM - DEMO",
    "SYNTHETIC DEMO DATA - NOT A REAL CLAIM",
    "Customer: Casey Sample",
    "Policy Number: POL-1001",
    "Vehicle: Toyota Corolla 2018",
    "Incident Date: 2025-03-01",
    "Incident: Side impact",
    "Repair estimate: approximately NGN 250,000",
  ],

  // POL-2002 ended in 2025; this 2026 incident is outside its coverage period.
  "expired-policy.pdf": [
    "MOTOR INSURANCE CLAIM - DEMO",
    "SYNTHETIC DEMO DATA - NOT A REAL CLAIM",
    "Customer: Morgan Demo",
    "Policy Number: POL-2002",
    "Vehicle: Nissan Sentra 2019",
    "Incident Date: 2026-06-15",
    "Incident: Windshield damage",
    "Repair estimate: approximately NGN 180,000",
  ],
};

for (const [name, lines] of Object.entries(documents)) {
  writeFileSync(new URL(name, dir), makePdf(lines));
}

// Not a PDF on purpose. Textract should refuse it, leading to document_unreadable.
writeFileSync(new URL("corrupt.pdf", dir), Buffer.from("this is not a pdf, just garbage bytes \u0000\u0001\u0002"));

console.log(`Wrote ${Object.keys(documents).length} synthetic PDFs and corrupt.pdf to scripts/sample-docs/`);
