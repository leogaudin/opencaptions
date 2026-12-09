import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { describe, test } from "node:test";

// Lists every side holds, each written once in the engine's testdata and tested on every side.
const shared = <T>(file: string): T =>
  JSON.parse(readFileSync(new URL(`../../../engine/testdata/${file}`, import.meta.url), "utf8"));

describe("the lists shared with the API, the engine and the phone", () => {
  test("the animations the style panel lists are the shared list, in order", () => {
    // Read from the source: the module imports through the app's `@/` alias, which a node test cannot.
    const source = readFileSync(new URL("../../src/lib/styleLooks.ts", import.meta.url), "utf8");
    const names = source.slice(
      source.indexOf("ANIMATION_NAMES"),
      source.indexOf("};", source.indexOf("ANIMATION_NAMES")),
    );
    const listed = [...names.matchAll(/^\s+(\w+): msg\(/gm)].map((m) => m[1]);
    assert.deepEqual(listed, shared<string[]>("animations.json"));
  });
});
