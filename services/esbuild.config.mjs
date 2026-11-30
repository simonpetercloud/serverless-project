// Build script: bundles each Lambda's TypeScript into ONE plain JavaScript file.
// Run it with "npm run build". Lambda runs JavaScript, not TypeScript, and a
// single bundled file (our code plus the libraries it uses) deploys simply.
import { build } from "esbuild";
import { copyFileSync } from "node:fs";

// Output: dist/<service>/index.js, which Terraform zips and deploys with handler "index.handler".
await build({
  // { output path: input file }. These paths decide where files land in dist/.
  entryPoints: {
    "create-claim/index": "create-claim/src/handler.ts",
    "get-claim/index": "get-claim/src/handler.ts",
    "extract-text/index": "extract-text/src/handler.ts",
    "validate-claim/index": "validate-claim/src/handler.ts",
  },
  outdir: "dist",
  bundle: true, // include imported libraries in the output file
  platform: "node", // the code runs on Node.js
  target: "node20", // match the Lambda runtime in infra/03-variables.tf
  format: "cjs", // CommonJS, which Lambda's Node runtime loads without extra setup
  sourcemap: false,
  minify: false, // keep it readable when debugging
});

// The PDF parser's Node worker runs beside the Lambda handler at runtime.
copyFileSync(
  new URL("./node_modules/pdf-parse/dist/pdf-parse/cjs/pdf.worker.mjs", import.meta.url),
  new URL("./dist/extract-text/pdf.worker.mjs", import.meta.url),
);

console.log("Built handlers into dist/");
