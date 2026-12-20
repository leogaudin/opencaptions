/**
 * What a captioner works with, wherever it runs (`server.ts` over an OpenCaptions server's API,
 * `local/` on this computer): the request and its outcome, a look with changes over it, the words as
 * captioned and fixes to them, and captions read from a file instead of transcribed.
 */
import { readFile } from "node:fs/promises";
import { basename, dirname, extname, join, resolve } from "node:path";
import {
  OpenCaptionsError,
  type RenderRequest,
  type StyleConfig,
  type TranscribeRequest,
  type Transcript,
} from "./client.ts";
import {
  type CaptionLine,
  captionLines,
  emphasizeWord,
  importSubtitles,
  mergeWords,
  replaceWords,
  setWord,
} from "./engine.ts";
import zones from "./generated/safeZones.json" with { type: "json" };
import { findLook, LOOKS, type Look } from "./looks.ts";

/** How far a job has got, from 0 to 1, and what it is doing. */
export type Progress = (fraction: number, message: string) => void;

export interface SaveOptions {
  format?: string;
  resolution?: RenderRequest["resolution"];
  frame_rate?: RenderRequest["frame_rate"];
  /** The captions alone, over green, with no sound: for compositing in an editor or Remotion. */
  captions_only?: boolean;
  /**
   * The captions alone over nothing, their transparency kept in the file (MOV, as ProRes 4444, or
   * WebM), with no sound: laid over anything in an editor, soft edges and all. Implies captions_only.
   */
  transparent?: boolean;
  /** Where the video goes; next to the source (or in the working folder) when left out. */
  output?: string;
}

export interface CaptionRequest extends SaveOptions {
  /** A video file on this computer, or a direct http(s) link to one. */
  source: string;
  look?: string;
  /** Style settings over the look. */
  style?: Partial<StyleConfig>;
  language?: string;
  model?: string;
  provider?: TranscribeRequest["provider"];
  /** A file of captions to use instead of transcribing (see `captionsFromFile`). */
  transcript?: string;
}

/** Save options with where the file goes by default: `stem`, given the format's extension. */
export type Destination = SaveOptions & { stem: string };

/**
 * Where a job that outlived the wait was left: hand it back to `resume` to carry on. Everything it
 * needs is in it, so nothing is kept between calls.
 */
export interface Ticket {
  project_id: string;
  job_id: string;
  step: "transcribe" | "save";
  save: Destination;
}

export type Outcome =
  | { done: true; project_id: string; output: string }
  | { done: false; ticket: Ticket; message: string };

export const isUrl = (source: string) => /^https?:\/\//i.test(source);

/**
 * Where a save writes when no output is given: next to the source, marked as captioned, without
 * the extension, which is the format's.
 */
/** What a save lays the captions over: the video, green (captions only), or nothing (transparent). */
export function backgroundOf(save: SaveOptions): RenderRequest["background"] {
  return save.transparent ? "transparent" : save.captions_only ? "green" : "video";
}

/** The format a save is made in: the one asked for, else MP4, or MOV when transparent (MP4 has no alpha). */
export function formatOf(save: SaveOptions): string {
  return save.format ?? (save.transparent ? "mov" : "mp4");
}

export function defaultOutput(source: string, captionsOnly = false): string {
  const name = isUrl(source)
    ? basename(new URL(source).pathname) || "video"
    : basename(source, extname(source));
  const stem = name.replace(extname(name), "") || "video";
  const folder = isUrl(source) ? process.cwd() : dirname(resolve(source));
  return join(folder, `${stem}.${captionsOnly ? "captions" : "captioned"}`);
}

/**
 * Where the block goes across when its alignment changes: a block aligned left or right is held by
 * that edge, so changing to or from one moves it there (or back to the middle). The editors' rule
 * (`positionOnAlign` on the web, `StyleConfig.positionX(afterAligning:)` in the app).
 */
function positionOnAlign(from: StyleConfig["align"], to: StyleConfig["align"], x: number): number {
  const edge = (a: StyleConfig["align"]) => a === "left" || a === "right";
  if (from === to || !(edge(from) || edge(to))) return x;
  if (to === "left") return EDGE_MARGIN;
  if (to === "right") return 1 - EDGE_MARGIN;
  return 0.5;
}

/** The margin a block aligned to an edge keeps from it, as a share of the frame's width. */
const EDGE_MARGIN = 0.06;

/**
 * A look with changes over it; without a look the changes go over `current`. A look over a style
 * keeps where the caption is, its size and how many words a line holds, which belong to the video,
 * as the editors apply one.
 */
export function styled(
  current: StyleConfig | null | undefined,
  look: string | undefined,
  changes: Partial<StyleConfig> = {},
  saved: Look[] = [],
): StyleConfig {
  // A project never styled draws as the first look, so changes alone go over that.
  let base = current ?? (LOOKS[0]?.config as StyleConfig);
  if (look) {
    const config = findLook(look, saved).config as StyleConfig;
    const { position_x, position_y, font_size, words_per_line, ...rest } = config;
    void [position_x, position_y, font_size, words_per_line];
    base = current
      ? {
          ...current,
          ...rest,
          position_x: positionOnAlign(current.align, config.align, current.position_x),
        }
      : config;
  }
  return { ...base, ...changes } as StyleConfig;
}

/**
 * The style a new project starts with for a video of `width` by `height`: `style`, its captions raised
 * clear of the buttons Reels, TikTok and Shorts lay over a vertical video, as the server and the app
 * start one (`safeZones.json`).
 */
export function startingStyle(style: StyleConfig, width: number, height: number): StyleConfig {
  const vertical = width > 0 && height > 0 && width / height <= zones.max_ratio;
  return vertical ? { ...style, position_y: zones.caption_y } : style;
}

/** A transcript's captions as they show, and every word with its index. */
export interface TranscriptView {
  lines: CaptionLine[];
  words: { index: number; text: string; start: number }[];
}

/** The words with their place in the captions, for checking names and spelling. */
export async function viewTranscript(
  transcript: Transcript | null | undefined,
  style: StyleConfig | null | undefined,
  offsetMs: number,
): Promise<TranscriptView> {
  if (!transcript) throw new OpenCaptionsError("This project has no captions yet.");
  const words = transcript.segments
    .flatMap((s) => s.words)
    .map((w, index) => ({ index, text: w.text, start: w.start }));
  const lines = await captionLines(transcript, style?.words_per_line ?? 3, offsetMs);
  return { lines, words };
}

/** Word `index` given `text` (empty removes it), or with `count`, that many words joined into one. */
export interface WordFix {
  index: number;
  /** The word's new text; left out, the text stays. */
  text?: string;
  count?: number;
  /** Marks the word to stand out (set larger in every look), or clears the mark. */
  emphasis?: boolean;
}

/** The fixes applied by the engine; the indices are the ones read before. */
export async function applyFixes(
  transcript: Transcript | null | undefined,
  fixes: WordFix[],
): Promise<Transcript> {
  if (!transcript) throw new OpenCaptionsError("This project has no captions yet.");
  // Last first: removing or joining words moves the ones after them, never the ones before.
  let fixed = transcript;
  for (const fix of [...fixes].sort((a, b) => b.index - a.index)) {
    if (fix.text !== undefined) {
      fixed =
        (fix.count ?? 1) > 1
          ? await mergeWords(fixed, fix.index, fix.count ?? 1, fix.text)
          : await setWord(fixed, fix.index, fix.text);
    }
    // A word emptied is removed, and there is nothing left to mark.
    if (fix.emphasis !== undefined && fix.text?.trim() !== "") {
      fixed = await emphasizeWord(fixed, fix.index, fix.emphasis);
    }
  }
  return fixed;
}

/** Every run of the words `find` replaced by `replacement` (`replaceWords`), and how many. */
export async function applyReplacement(
  transcript: Transcript | null | undefined,
  find: string,
  replacement: string,
  matchCase = false,
): Promise<{ transcript: Transcript; count: number }> {
  if (!transcript) throw new OpenCaptionsError("This project has no captions yet.");
  if (!find.trim()) throw new OpenCaptionsError("Say which words to replace.");
  return replaceWords(transcript, find, replacement, matchCase);
}

/**
 * The captions in a file, for a video of `duration` seconds: the API's Transcript JSON as it is, or a
 * SubRip or WebVTT file's cues read by the engine, its words in `language` (undetermined without one).
 */
export async function captionsFromFile(
  path: string,
  duration: number,
  language?: string,
): Promise<Transcript> {
  const bytes = await readFile(path);
  const text = bytes.toString("utf8");
  if (text.trimStart().startsWith("{")) return JSON.parse(text) as Transcript;
  const base: Transcript = {
    schema_version: 1,
    language: language && language !== "auto" ? language : "und",
    language_detection: "manual",
    duration,
    segments: [],
  };
  try {
    return await importSubtitles(base, bytes);
  } catch {
    throw new OpenCaptionsError(
      `No captions could be read from ${path}: it should be an SRT or WebVTT file whose times fall ` +
        "within the video, or the API's Transcript JSON.",
    );
  }
}
