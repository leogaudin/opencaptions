/**
 * The speech models judged for a language: the suggestion follows the measurements, a faster model
 * level within noise wins, and a language nobody measured gets the best overall with what to try next.
 */
import assert from "node:assert/strict";
import { test } from "node:test";
import { compare, factsFor, type SpeechModel } from "../src/models.ts";

const runs = "on the OpenCaptions server" as const;
const PARAKEET = "bg hr cs da nl en et fi fr de el hu it lv lt mt pl pt ro ru sk sl es sv uk".split(
  " ",
);
const server: SpeechModel[] = [
  { id: "small", label: "Small", languages: null, facts: factsFor("small"), runs },
  {
    id: "parakeet-ultra",
    label: "Parakeet Ultra",
    languages: PARAKEET,
    facts: factsFor("parakeet-ultra"),
    runs,
  },
  {
    id: "large-v3-turbo",
    label: "Large v3",
    languages: null,
    facts: factsFor("large-v3-turbo"),
    runs,
  },
  {
    id: "omnilingual",
    label: "Omnilingual ASR",
    languages: null,
    facts: factsFor("omnilingual"),
    runs,
  },
];

test("every offered model has its measurements in the package's copy", () => {
  for (const m of server) assert.ok(m.facts, m.id);
});

test("the most accurate model measured in the language is suggested", () => {
  assert.equal(compare(server, "pl").suggested, "large-v3-turbo"); // 6.2 against Parakeet's 8.6
  assert.equal(compare(server, "ja").suggested, "large-v3-turbo");
  assert.equal(compare(server, "ha").suggested, "omnilingual"); // 23.0 against Whisper's 98.9
});

test("a faster model within noise of the most accurate is suggested instead", () => {
  const fr = compare(server, "fr"); // Large v3 7.4, Parakeet 7.9: level, and Parakeet is faster
  assert.equal(fr.suggested, "parakeet-ultra");
  assert.match(fr.why, /within 2 points/);
});

test("a model that does not take the language is listed last, and says so", () => {
  const ha = compare(server, "ha");
  const last = ha.models.at(-1);
  assert.equal(last?.id, "parakeet-ultra");
  assert.equal(last?.takes_language, false);
});

test("a language nobody measured gets the best overall, and what to try next", () => {
  const vi = compare(server, "vi");
  assert.equal(vi.suggested, "large-v3-turbo");
  assert.match(vi.why, /No model here was measured/);
  assert.match(vi.why, /try Small or Omnilingual ASR/);
  assert.equal(vi.models[0]?.error_rate, null);
});

test("on this computer, Omnilingual is suggested where Parakeet does not go", () => {
  const local = server.filter((m) => m.id === "parakeet-ultra" || m.id === "omnilingual");
  assert.equal(compare(local, "en").suggested, "parakeet-ultra");
  assert.equal(compare(local, "ja").suggested, "omnilingual");
});

test("a server that fixes the model has nothing to compare", () => {
  const none = compare([], "fr");
  assert.equal(none.suggested, null);
  assert.match(none.why, /does not let a request choose/);
});
