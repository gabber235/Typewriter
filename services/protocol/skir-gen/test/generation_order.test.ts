import { afterAll, expect, test } from "bun:test";
import { cpSync, globSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { repository } from "./support.js";

const workspace = mkdtempSync(join(tmpdir(), "skir-order-"));
afterAll(() => rmSync(workspace, { recursive: true }));

/** Runs the repository's `skir gen` into its own directory and returns what it printed and generated. */
async function generate(name: string, preload: readonly string[] = []) {
  const root = join(workspace, name);
  cpSync(repository("skir.yml"), join(root, "skir.yml"));
  cpSync(repository("skir-src"), join(root, "skir-src"), { recursive: true });
  const skir = Bun.spawn(
    [process.execPath, ...preload, Bun.resolveSync("skir/dist/compiler.js", import.meta.dir), "gen", "--root", root],
    { cwd: repository("."), stdout: "pipe", stderr: "pipe" },
  );
  const [output, errors, status] = await Promise.all([
    new Response(skir.stdout).text(),
    new Response(skir.stderr).text(),
    skir.exited,
  ]);
  expect({ status, output: status === 0 ? "" : output + errors }).toEqual({ status: 0, output: "" });
  const files = globSync("**/skirout/**/*.*", { cwd: root }).sort();
  return { output, files: Object.fromEntries(files.map((file) => [file, readFileSync(join(root, file), "utf8")])) };
}

// Skir finds its files in an order that changes between runs and machines. Output that followed it
// would change on an unchanged commit and rebuild whatever compiles against it.
test("skir gen writes the same files whatever order it finds the Skir sources in", async () => {
  const [found, reversed] = await Promise.all([
    generate("found"),
    generate("reversed", ["--preload", join(import.meta.dir, "reversed_file_walk.ts")]),
  ]);
  expect(reversed.output).toContain("reversed file walk");
  expect(Object.keys(found.files).length).toBeGreaterThan(0);
  expect(reversed.files).toEqual(found.files);
}, 30_000);
