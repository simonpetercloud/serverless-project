// Ensure output directories exist before each handler bundle is written.
import { mkdir } from "node:fs/promises";
import { build } from "esbuild";

// Each Lambda is bundled separately so Terraform can deploy only its handler and dependencies.
const functions = [
  { name: "create-claim", entryPoint: "create-claim/src/handler.ts" },
  { name: "get-claim", entryPoint: "get-claim/src/handler.ts" },
];

// Build both functions concurrently as minified CommonJS for the managed Node.js runtime.
await Promise.all(
  functions.map(async ({ name, entryPoint }) => {
    const outputDirectory = `dist/${name}`;
    await mkdir(outputDirectory, { recursive: true });
    await build({
      entryPoints: [entryPoint],
      outfile: `${outputDirectory}/index.js`,
      bundle: true,
      platform: "node",
      target: "node22",
      format: "cjs",
      minify: true,
      sourcemap: false,
    });
  }),
);
