import { expect, test } from "bun:test";

import { importCodeGenerator } from "skir/dist/config_parser.js";
import type { Module } from "skir-internal";

import { loadSkirInput, SKIR_GENERATORS } from "./support.js";

// Skir collects modules in its file walk order, which changes between runs and machines. Output
// that followed it would change on an unchanged commit and rebuild whatever compiles against it.
test("every skir.yml generator writes the same files whatever order Skir collects modules in", async () => {
  const { modules, recordMap } = await loadSkirInput();
  for (const { mod, config } of SKIR_GENERATORS) {
    // Loaded the way `skir gen` loads it, so this is the generator package skir resolves.
    const generator = await importCodeGenerator(mod);
    const parsedConfig = generator.configType.parse(config);
    const files = (order: readonly Module[]) =>
      Object.fromEntries(
        generator
          .generateCode({ modules: order, recordMap, config: parsedConfig })
          .files.map((file) => [file.path, file.code]),
      );
    expect({ mod, files: files([...modules].reverse()) }).toEqual({ mod, files: files(modules) });
  }
});
