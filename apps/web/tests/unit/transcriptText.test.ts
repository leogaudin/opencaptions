import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
  formatTranscript,
  highlight,
  type Parsed,
  parseTranscript,
  type Transcript,
} from "../../src/lib/transcriptText.ts";

const base: Transcript = {
  schema_version: 1,
  language: "fr",
  language_detection: "auto",
  duration: 10,
  segments: [],
};

const word = (text: string, start: number, end: number) => ({ text, start, end, confidence: 1 });

const sample: Transcript = {
  ...base,
  segments: [
    {
      id: "a",
      start: 0.5,
      end: 1.3,
      text: "un deux",
      words: [word("un", 0.5, 0.9), word("deux", 0.9, 1.3)],
    },
    { id: "b", start: 2, end: 2.4, text: "trois", words: [word("trois", 2, 2.4)] },
  ],
};

function ok(parsed: Parsed): Transcript {
  assert.ok(parsed.ok, `expected success, got ${JSON.stringify(parsed)}`);
  return parsed.transcript;
}

describe("the raw editor", () => {
  it("keeps a word marked to stand out, and writes no mark on the others", () => {
    const marked: Transcript = {
      ...sample,
      segments: sample.segments.map((s, i) =>
        i === 0
          ? { ...s, words: [{ ...word("un", 0.5, 0.9), emphasis: true }, word("deux", 0.9, 1.3)] }
          : s,
      ),
    };
    const text = formatTranscript(marked);
    assert.equal(text.split('"emphasis": true').length, 2, "written once");
    const back = ok(parseTranscript(text, base));
    assert.deepEqual(
      back.segments.flatMap((s) => s.words.map((w) => w.emphasis ?? false)),
      [true, false, false],
    );
    assert.ok(!("emphasis" in (back.segments[0]?.words[1] ?? {})));
  });

  it("shows a word to a line, without what is worked out from the words", () => {
    const text = formatTranscript(sample);
    assert.ok(text.includes('{ "text": "un", "start": 0.5, "end": 0.9, "confidence": 1 }'));
    assert.equal(text.split("\n").filter((l) => l.includes('"text"')).length, 3);
    assert.ok(!text.includes('"un deux"'), "the segment's text is rebuilt, not edited");
  });

  it("round-trips: what is shown comes back as the same transcript", () => {
    assert.deepEqual(ok(parseTranscript(formatTranscript(sample), base)), sample);
  });

  it("rebuilds a segment's span and text from its words after an edit", () => {
    const edited = formatTranscript(sample)
      .replace('"un"', '"UN  bis"')
      .replace('"start": 0.5', '"start": 0.25');
    const [first] = ok(parseTranscript(edited, base)).segments;
    assert.equal(first?.text, "UN bis deux");
    assert.equal(first?.start, 0.25);
  });

  it("names the segment and word that are wrong", () => {
    const bad = (mutate: (t: Transcript) => void) => {
      const copy = structuredClone(sample);
      mutate(copy);
      return parseTranscript(JSON.stringify(copy), base);
    };
    const end = bad((t) => {
      const w = t.segments[1]?.words[0];
      if (w) w.end = 1;
    });
    assert.deepEqual(end, { ok: false, code: "word", segment: 2, word: 1 });
    const order = bad((t) => {
      const w = t.segments[1]?.words[0];
      if (w) w.start = 0.1;
    });
    assert.deepEqual(order, { ok: false, code: "order", segment: 2, word: 1 });
    const blank = bad((t) => {
      const w = t.segments[0]?.words[1];
      if (w) w.text = "  ";
    });
    assert.deepEqual(blank, { ok: false, code: "word", segment: 1, word: 2 });
  });

  it("refuses what is not JSON, not a transcript, or has no words", () => {
    const json = parseTranscript("{ nope", base);
    assert.ok(!json.ok && json.code === "json");
    assert.deepEqual(parseTranscript("[]", base), { ok: false, code: "shape" });
    assert.deepEqual(parseTranscript('{"segments":[{"words":3}]}', base), {
      ok: false,
      code: "shape",
    });
    assert.deepEqual(parseTranscript('{"segments":[]}', base), { ok: false, code: "empty" });
  });

  it("gives a new segment an id, and keeps the video's length when the words end sooner", () => {
    const t = ok(
      parseTranscript('{"segments":[{"words":[{"text":"a","start":1,"end":2}]}]}', base),
    );
    assert.ok((t.segments[0]?.id.length ?? 0) > 8);
    assert.equal(t.duration, 10);
    assert.equal(t.language, "fr");
    const long = ok(
      parseTranscript('{"segments":[{"words":[{"text":"a","start":1,"end":30}]}]}', base),
    );
    assert.equal(long.duration, 30);
  });
});

describe("importing our JSON", () => {
  // Subtitle files are the engine's to read (apps/engine/src/subtitles.rs and its tests).
  it("takes our JSON export as it is", () => {
    assert.deepEqual(ok(parseTranscript(JSON.stringify(sample), base)), sample);
  });
});

describe("highlighting", () => {
  it("splits the text into pieces that join back to it exactly", () => {
    const text = formatTranscript(sample);
    assert.equal(
      highlight(text)
        .map((t) => t.text)
        .join(""),
      text,
    );
    assert.equal(
      highlight('{ nope "x')
        .map((t) => t.text)
        .join(""),
      '{ nope "x',
    );
  });

  it("tells keys from strings and numbers", () => {
    const kinds = highlight('{ "text": "un", "start": 0.5 }').filter((t) => t.kind !== "plain");
    assert.deepEqual(
      kinds.map((t) => [t.kind, t.text]),
      [
        ["punctuation", "{"],
        ["key", '"text"'],
        ["punctuation", ":"],
        ["string", '"un"'],
        ["punctuation", ","],
        ["key", '"start"'],
        ["punctuation", ":"],
        ["number", "0.5"],
        ["punctuation", "}"],
      ],
    );
  });

  it("keeps an escaped quote inside its string", () => {
    const [token] = highlight('"a\\"b"');
    assert.deepEqual(token, { kind: "string", text: '"a\\"b"' });
  });
});
