import { describe, expect, test } from "bun:test";

import { generatorFor } from "../src/routes/index.js";
import { loadSkirInput, MANIFEST_PATH } from "./support.js";

describe("generator entry points", () => {
  test("the config takes only the manifest and the Dart import prefix", () => {
    const { configType } = generatorFor("rust");
    expect(configType.safeParse({ manifest: MANIFEST_PATH }).success).toBe(true);
    expect(configType.safeParse({ manifest: MANIFEST_PATH, target: "rust" }).success).toBe(false);
    expect(configType.safeParse({ manifest: MANIFEST_PATH, executable: "generator" }).success).toBe(false);
  });

  test("the Dart target requires the import prefix", async () => {
    const input = await loadSkirInput({ dartImportUriPrefix: undefined });
    expect(() => generatorFor("dart").generateCode(input)).toThrow("importUriPrefix");
    expect(generatorFor("kotlin").generateCode(input).files.length).toBeGreaterThan(0);
  });

  test("the server of a caller bound watch registers for every caller in its realm", async () => {
    const { files } = generatorFor("kotlin").generateCode(await loadSkirInput());
    const code = files.map((file) => file.code).join("\n");
    const server = code.split("val RealmRouteScope.viewWatch get() =")[1]?.split("\n)")[0];
    expect(server).toContain('subscribedWhere("organization" to organizationId, "realm" to realmId)');
    expect(server).toContain("updateAddress");
  });
});
