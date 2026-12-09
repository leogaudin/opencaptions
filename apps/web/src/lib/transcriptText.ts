/**
 * The transcript as text a person can edit.
 *
 * `formatTranscript` and `parseTranscript` are the raw editor: JSON, one word to a line, with
 * what is worked out from the words (a segment's span and text) left out and rebuilt on the
 * way back. Subtitle files are the engine's to read (`lib/subtitles`).
 *
 * Pure and free of the app's imports, so the unit tests run it as it is. A failure is a code
 * and its values, never a sentence: the screen words it in the user's language.
 */

export interface Word {
  text: string;
  start: number;
  end: number;
  confidence: number;
  /** Marked to stand out; left out when it is not, as the API writes it. */
  emphasis?: boolean;
}

export interface Segment {
  id: string;
  words: Word[];
  start: number;
  end: number;
  text: string;
}

export interface Transcript {
  schema_version: number;
  language: string;
  language_detection: "auto" | "manual";
  duration: number;
  segments: Segment[];
}

export type TextError =
  | { code: "json"; message: string }
  | { code: "shape" }
  | { code: "word"; segment: number; word: number }
  | { code: "order"; segment: number; word: number }
  | { code: "empty" }
  | { code: "format" };

export type Parsed =
  | { ok: true; transcript: Transcript; words: number }
  | ({ ok: false } & TextError);

const fail = (error: TextError): Parsed => ({ ok: false, ...error });

const ms = (seconds: number): number => Math.round(seconds * 1000) / 1000;

/** The raw editor's text: the transcript as JSON, a word to a line. */
export function formatTranscript(t: Transcript): string {
  const word = (w: Word): string =>
    `        { "text": ${JSON.stringify(w.text)}, "start": ${w.start}, "end": ${w.end}, "confidence": ${w.confidence}${w.emphasis ? ', "emphasis": true' : ""} }`;
  const segments = t.segments.map(
    (s) =>
      `    {\n      "id": ${JSON.stringify(s.id)},\n      "words": [\n${s.words.map(word).join(",\n")}\n      ]\n    }`,
  );
  return [
    "{",
    `  "schema_version": ${t.schema_version},`,
    `  "language": ${JSON.stringify(t.language)},`,
    `  "language_detection": ${JSON.stringify(t.language_detection)},`,
    `  "duration": ${t.duration},`,
    `  "segments": [\n${segments.join(",\n")}\n  ]`,
    "}",
  ].join("\n");
}

const isRecord = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);

/** A word as typed, or null when it is not one: text, and a start and end in seconds. */
function readWord(raw: unknown): Word | null {
  if (!isRecord(raw)) return null;
  const { text, start, end, confidence, emphasis } = raw;
  if (typeof text !== "string" || typeof start !== "number" || typeof end !== "number") return null;
  const clean = text.split(/\s+/).filter(Boolean).join(" ");
  if (!clean || !Number.isFinite(start) || !Number.isFinite(end) || start < 0 || end < start) {
    return null;
  }
  const sure = typeof confidence === "number" && confidence >= 0 && confidence <= 1;
  const word: Word = {
    text: clean,
    start: ms(start),
    end: ms(end),
    confidence: sure ? confidence : 1,
  };
  if (emphasis === true) word.emphasis = true;
  return word;
}

/** Segments from the words in each, with the span and the text every segment carries. */
function build(groups: { id?: string; words: Word[] }[], base: Transcript): Parsed {
  const used = new Set<string>();
  const segments: Segment[] = [];
  for (const group of groups) {
    const { words } = group;
    const first = words[0];
    const last = words[words.length - 1];
    if (!first || !last) continue;
    const id = group.id && !used.has(group.id) ? group.id : crypto.randomUUID();
    used.add(id);
    segments.push({
      id,
      words,
      start: first.start,
      end: last.end,
      text: words.map((w) => w.text).join(" "),
    });
  }
  const count = segments.reduce((n, s) => n + s.words.length, 0);
  if (count === 0) return fail({ code: "empty" });
  const end = segments[segments.length - 1]?.end ?? 0;
  return {
    ok: true,
    words: count,
    transcript: { ...base, duration: Math.max(base.duration, end), segments },
  };
}

/** The raw editor's text back into a transcript, or what is wrong with it and where. */
export function parseTranscript(text: string, base: Transcript): Parsed {
  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch (e) {
    return fail({ code: "json", message: (e as Error).message });
  }
  if (!isRecord(data) || !Array.isArray(data.segments)) return fail({ code: "shape" });

  const groups: { id?: string; words: Word[] }[] = [];
  let previous = 0;
  for (const [s, rawSegment] of data.segments.entries()) {
    if (!isRecord(rawSegment) || !Array.isArray(rawSegment.words)) return fail({ code: "shape" });
    const words: Word[] = [];
    for (const [w, rawWord] of rawSegment.words.entries()) {
      const word = readWord(rawWord);
      if (!word) return fail({ code: "word", segment: s + 1, word: w + 1 });
      if (word.start < previous) return fail({ code: "order", segment: s + 1, word: w + 1 });
      previous = word.start;
      words.push(word);
    }
    groups.push({ id: typeof rawSegment.id === "string" ? rawSegment.id : undefined, words });
  }
  const language =
    typeof data.language === "string" && data.language ? data.language : base.language;
  const manual = data.language_detection === "manual" || data.language_detection === "auto";
  return build(groups, {
    ...base,
    language,
    language_detection: manual
      ? (data.language_detection as "auto" | "manual")
      : base.language_detection,
  });
}

export type Token = { kind: "key" | "string" | "number" | "punctuation" | "plain"; text: string };

/** The raw editor's JSON split into pieces to colour; the pieces join back to exactly `text`. */
export function highlight(text: string): Token[] {
  const pattern = /("(?:[^"\\\n]|\\.)*")(\s*:)?|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|([{}[\],:])/g;
  const tokens: Token[] = [];
  let last = 0;
  for (const m of text.matchAll(pattern)) {
    if (m.index > last) tokens.push({ kind: "plain", text: text.slice(last, m.index) });
    if (m[1] !== undefined) {
      tokens.push({ kind: m[2] ? "key" : "string", text: m[1] });
      if (m[2]) tokens.push({ kind: "punctuation", text: m[2] });
    } else if (m[3] !== undefined) tokens.push({ kind: "number", text: m[3] });
    else tokens.push({ kind: "punctuation", text: m[4] ?? "" });
    last = m.index + m[0].length;
  }
  if (last < text.length) tokens.push({ kind: "plain", text: text.slice(last) });
  return tokens;
}
