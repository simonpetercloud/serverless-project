import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    // The handlers run on Node APIs and tests live beside each service under test/.
    environment: "node",
    include: ["**/test/**/*.test.ts"],
    // Reset mock calls and restore spies between cases to prevent cross-test state.
    clearMocks: true,
    restoreMocks: true,
  },
});
