import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { STEP, sample } from "../../src/lib/tileSample.ts";

describe("the sample caption a tile is drawn from", () => {
  it("is three words by default", () => {
    const words = sample().segments[0]?.words ?? [];
    assert.deepEqual(
      words.map((w) => w.text),
      ["Make", "it", "pop"],
    );
  });

  it("times its words one after another", () => {
    const t = sample(["a", "b"]);
    assert.deepEqual(
      t.segments[0]?.words.map((w) => [w.start, w.end]),
      [
        [0, STEP],
        [STEP, 2 * STEP],
      ],
    );
    assert.equal(t.duration, 2 * STEP);
  });
});
