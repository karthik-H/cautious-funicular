import { execSync } from "node:child_process";
import { rmSync } from "node:fs";

export default function setup() {
  const env = { ...process.env, DATABASE_URL: "file:./test.db" };
  rmSync("test.db", { force: true });
  execSync("npx prisma migrate deploy", { env, stdio: "ignore" });
  return () => rmSync("test.db", { force: true });
}
