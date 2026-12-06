import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    env: {
      DATABASE_URL: "file:./test.db",
      JWT_SECRET: "test-secret",
    },
    globalSetup: ["./tests/globalSetup.ts"],
    // All test files share one SQLite database, so run them one at a time.
    fileParallelism: false,
  },
});
