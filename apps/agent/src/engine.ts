/**
 * The caption engine, through the same WebAssembly file the web editor loads: a word is fixed, a
 * frame drawn and a file's FFmpeg command made by the code every editor and the render server use,
 * never by a second implementation here.
 */
import { readdir, readFile } from "node:fs/promises";
import type { StyleConfig, Transcript } from "./client.ts";

interface Exports {
  memory: WebAssembly.Memory;
  oc_alloc(len: number): number;
  oc_result_ptr(): number;
  oc_result_len(): number;
  oc_caption_lines(ptr: number, len: number, wordsPerLine: number, offsetMs: number): number;
  oc_set_word(ptr: number, len: number, index: number, textPtr: number, textLen: number): number;
  oc_emphasize_word(ptr: number, len: number, index: number, on: number): number;
  oc_merge_words(
    ptr: number,
    len: number,
    index: number,
    count: number,
    textPtr: number,
    textLen: number,
  ): number;
  oc_replace_words(
    ptr: number,
    len: number,
    findPtr: number,
    findLen: number,
    withPtr: number,
    withLen: number,
    matchCase: number,
  ): number;
  oc_import_subtitles(ptr: number, len: number, filePtr: number, fileLen: number): number;
  oc_words_from_tokens(ptr: number, len: number): number;
  oc_segments_from_words(ptr: number, len: number): number;
  oc_loudness_new(sampleRate: number): number;
  oc_loudness_push(meter: number, ptr: number, len: number): number;
  oc_loudness_finish(meter: number, ptr: number, len: number): number;
  oc_add_font(ptr: number, len: number): number;
  oc_has_font(namePtr: number, nameLen: number): number;
  oc_fallback_fonts(ptr: number, len: number): number;
  oc_add_requested_font(namePtr: number, nameLen: number, ptr: number, len: number): number;
  oc_scene_new(ptr: number, len: number): number;
  oc_scene_free(scene: number): void;
  oc_render(scene: number, t: number): number;
  oc_frame_ptr(scene: number): number;
  oc_encode_plan(scene: number, ptr: number, len: number): number;
  oc_subtitles(
    ptr: number,
    len: number,
    wordsPerLine: number,
    offsetMs: number,
    format: number,
  ): number;
}

/** One caption as it shows on the video: `count` words from word `from`, times in seconds. */
export interface CaptionLine {
  from: number;
  count: number;
  start: number;
  end: number;
  text: string;
}

const WASM = new URL("../engine/opencaptions_engine.wasm", import.meta.url);
/** The faces the render server bundles (apps/engine/fonts), copied beside the WebAssembly. */
const FONTS = new URL("../engine/fonts/", import.meta.url);
const encoder = new TextEncoder();
const decoder = new TextDecoder();

let loaded: Promise<Exports> | undefined;

function exports(): Promise<Exports> {
  loaded ??= readFile(WASM).then(async (bytes) => {
    const { instance } = await WebAssembly.instantiate(bytes, {});
    return instance.exports as unknown as Exports;
  });
  return loaded;
}

function copyIn(x: Exports, bytes: Uint8Array): [number, number] {
  const ptr = x.oc_alloc(bytes.length);
  new Uint8Array(x.memory.buffer, ptr, bytes.length).set(bytes);
  return [ptr, bytes.length];
}

function result<T>(x: Exports, ok: number): T {
  const text = decoder.decode(
    new Uint8Array(x.memory.buffer, x.oc_result_ptr(), x.oc_result_len()),
  );
  if (!ok) throw new Error(`the caption engine refused it: ${text}`);
  return JSON.parse(text) as T;
}

const json = (x: Exports, value: unknown) => copyIn(x, encoder.encode(JSON.stringify(value)));
const text = (x: Exports, value: string) => copyIn(x, encoder.encode(value));

export async function captionLines(
  t: Transcript,
  wordsPerLine: number,
  offsetMs: number,
): Promise<CaptionLine[]> {
  const x = await exports();
  return result(x, x.oc_caption_lines(...json(x, t), wordsPerLine, offsetMs));
}

/** Word `index` (counted across segments) given `text`; empty text removes it. */
export async function setWord(t: Transcript, index: number, word: string): Promise<Transcript> {
  const x = await exports();
  return result(x, x.oc_set_word(...json(x, t), index, ...text(x, word)));
}

/** Word `index` marked to stand out (set larger in every look), or the mark cleared. */
export async function emphasizeWord(
  t: Transcript,
  index: number,
  on: boolean,
): Promise<Transcript> {
  const x = await exports();
  return result(x, x.oc_emphasize_word(...json(x, t), index, on ? 1 : 0));
}

/** `count` words from `index` replaced by one word `text`, spanning them all. */
export async function mergeWords(
  t: Transcript,
  index: number,
  count: number,
  word: string,
): Promise<Transcript> {
  const x = await exports();
  return result(x, x.oc_merge_words(...json(x, t), index, count, ...text(x, word)));
}

/**
 * Every run of the words `find`, whatever the punctuation around them and, unless `matchCase`, their
 * case, replaced by the words `replacement`, each keeping the timing and punctuation of the word it
 * stands for (none removes them); `count` is how many runs.
 */
export async function replaceWords(
  t: Transcript,
  find: string,
  replacement: string,
  matchCase = false,
): Promise<{ transcript: Transcript; count: number }> {
  const x = await exports();
  return result(
    x,
    x.oc_replace_words(...json(x, t), ...text(x, find), ...text(x, replacement), matchCase ? 1 : 0),
  );
}

/**
 * How loud the voice is through the audio `samples` (mono, at `sampleRate`), for the pulse look:
 * the engine's meter, fed a buffer at a time, finished for the transcript of the same audio.
 */
export async function loudness(
  samples: Float32Array,
  sampleRate: number,
  t: Transcript,
): Promise<NonNullable<Transcript["loudness"]>> {
  const x = await exports();
  const meter = x.oc_loudness_new(sampleRate);
  const step = 1 << 20;
  for (let at = 0; at < samples.length; at += step) {
    const part = samples.subarray(at, Math.min(samples.length, at + step));
    x.oc_loudness_push(
      meter,
      ...copyIn(x, new Uint8Array(part.buffer, part.byteOffset, part.byteLength)),
    );
  }
  return result(x, x.oc_loudness_finish(meter, ...json(x, t)));
}

/**
 * `t` with its words replaced by a SubRip or WebVTT file's (its bytes), each cue timed across its words;
 * everything else, its duration (the video's length) included, is `t`'s own.
 */
export async function importSubtitles(t: Transcript, file: Uint8Array): Promise<Transcript> {
  const x = await exports();
  return result(x, x.oc_import_subtitles(...json(x, t), ...copyIn(x, file)));
}

/** A speech model's piece of text, timed in seconds, with how sure it was of it (0 to 1). */
export interface Token {
  text: string;
  start: number;
  end: number;
  confidence: number;
}

export type Word = Transcript["segments"][number]["words"][number];

/**
 * The words a transducer model's pieces (Parakeet's) make, each ending no later than the next begins:
 * the transcript crate's rule (`opencaptions_transcript::tokens::words`, shipped in the engine's
 * WebAssembly), which the server mirrors and the iPhone app runs too.
 */
export async function wordsFromTokens(tokens: Token[]): Promise<Word[]> {
  const x = await exports();
  return result(x, x.oc_words_from_tokens(...json(x, tokens)));
}

/** Words as a transcript's segments, each ending at a sentence's end (`tokens::segments`). */
export async function segmentsFromWords(words: Word[]): Promise<Transcript["segments"]> {
  const x = await exports();
  return result(x, x.oc_segments_from_words(...json(x, words)));
}

/** The captions as SubRip or WebVTT, cue for cue the caption lines. */
export async function subtitles(
  t: Transcript,
  wordsPerLine: number,
  offsetMs: number,
  format: "srt" | "vtt",
): Promise<string> {
  const x = await exports();
  return result(x, x.oc_subtitles(...json(x, t), wordsPerLine, offsetMs, format === "srt" ? 0 : 1));
}

let bundled: Promise<void> | undefined;

/** The bundled faces, registered once, in name order as the render server loads them. */
function bundledFonts(x: Exports): Promise<void> {
  bundled ??= readdir(FONTS).then(async (files) => {
    for (const file of files.filter((f) => /\.(ttf|otf)$/i.test(f)).sort()) {
      x.oc_add_font(...copyIn(x, await readFile(new URL(file, FONTS))));
    }
  });
  return bundled;
}

/** Whether a family can be drawn without fetching it. */
export async function hasFont(family: string): Promise<boolean> {
  const x = await exports();
  await bundledFonts(x);
  return x.oc_has_font(...text(x, family)) === 1;
}

/** Registers a family fetched for the style (`fonts.ts`). False if it is not a usable font. */
export async function addFont(family: string, bytes: Uint8Array): Promise<boolean> {
  const x = await exports();
  await bundledFonts(x);
  return x.oc_add_requested_font(...text(x, family), ...copyIn(x, bytes)) === 1;
}

/** The families the words need beyond the bundled faces (Noto Sans JP for a Japanese caption). */
export async function fallbackFonts(t: Transcript): Promise<string[]> {
  const x = await exports();
  return result(x, x.oc_fallback_fonts(...json(x, t)));
}

/** What `encode::plan` answers: FFmpeg's arguments, and the band of each frame to pipe in. */
export interface EncodePlan {
  args: string[];
  frames: number;
  band: [number, number, number, number];
  content_type: string;
}

/** `encode::Output`: the source, the file, and how it is encoded. */
export interface EncodeOutput {
  source: string;
  output: string;
  /** Options FFmpeg takes before opening the source. */
  source_options?: string[];
  source_transfer: string;
  duration: number;
  fps: number;
  codec: string;
  crf: number | null;
  pro_res_profile: string | null;
  background: "video" | "green" | "transparent";
}

/** A scene laid out once and drawn frame by frame, as the render server draws an export. */
export class Scene {
  private readonly x: Exports;
  private readonly handle: number;
  private readonly width: number;

  private constructor(x: Exports, handle: number, width: number) {
    this.x = x;
    this.handle = handle;
    this.width = width;
  }

  static async create(input: {
    transcript: Transcript;
    style: StyleConfig;
    width: number;
    height: number;
    caption_offset_ms: number;
    /** Families registered with `addFont` that draw what the style's font cannot (`fallbackFonts`). */
    fallback_fonts: string[];
  }): Promise<Scene> {
    const x = await exports();
    await bundledFonts(x);
    const handle = x.oc_scene_new(...json(x, input));
    if (!handle) result(x, 0);
    return new Scene(x, handle, input.width);
  }

  plan(output: EncodeOutput): EncodePlan {
    return result(this.x, this.x.oc_encode_plan(this.handle, ...json(this.x, output)));
  }

  /** The `band` (x, y, w, h) of the frame at `t` seconds, as RGBA rows, into `into`. */
  band(t: number, [bx, by, bw, bh]: EncodePlan["band"], into: Uint8Array): void {
    this.x.oc_render(this.handle, t);
    const frame = new Uint8Array(this.x.memory.buffer, this.x.oc_frame_ptr(this.handle));
    const row = bw * 4;
    for (let y = 0; y < bh; y++) {
      const start = ((by + y) * this.width + bx) * 4;
      into.set(frame.subarray(start, start + row), y * row);
    }
  }

  free(): void {
    this.x.oc_scene_free(this.handle);
  }
}
