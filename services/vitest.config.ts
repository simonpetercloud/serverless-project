// Settings for the test runner (Vitest). Run the tests with "npm test".
import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    environment: "node",
    // Test files live in each service's test/ folder.
    include: ["**/test/**/*.test.ts"],
    exclude: ["node_modules", "dist"],
  },
});
