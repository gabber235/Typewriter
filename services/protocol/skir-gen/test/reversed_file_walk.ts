// Preloaded into a `skir gen` run by generation_order.test.ts: Skir finds its files in reverse.
import { realpathSync } from "node:fs";
import { dirname } from "node:path";

const skir = dirname(realpathSync(Bun.resolveSync("skir/dist/compiler.js", import.meta.dir)));
const { glob } = await import(Bun.resolveSync("glob", skir));

Bun.plugin({
  name: "reversed-file-walk",
  setup(build) {
    build.module("glob", () => ({
      loader: "object",
      exports: {
        glob: async (...input: unknown[]) => {
          console.log("reversed file walk");
          return (await glob(...input)).reverse();
        },
      },
    }));
  },
});
