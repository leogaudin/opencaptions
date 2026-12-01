/**
 * Captions from subtitles someone already has: a SubRip or WebVTT file, read by the engine into the
 * words of a transcript, each cue timed across its words (or by WebVTT's word tags).
 */
import { loadCaptionEditor } from "@/lib/engine";
import { type Parsed, parseTranscript } from "@/lib/transcriptText";
import type { Transcript } from "@/types";

/** What a picker of subtitle files offers. */
export const SUBTITLE_FILES = ".srt,.vtt,application/x-subrip,text/vtt";

/** The transcript a `duration`-second video starts from, in `language`, with no words yet. */
export function emptyTranscript(language: string, duration: number): Transcript {
  return { schema_version: 1, language, language_detection: "manual", duration, segments: [] };
}

/**
 * `base` with its words replaced by the subtitle file's. Everything else is `base`'s own, its duration (the
 * video's length, past which cues are dropped) included. Throws for a file with no cues within the video.
 */
export async function readSubtitles(file: File, base: Transcript): Promise<Transcript> {
  const [editor, bytes] = await Promise.all([loadCaptionEditor(), file.arrayBuffer()]);
  return editor.importSubtitles(base, new Uint8Array(bytes));
}

/**
 * A file imported into the transcript `base`: our JSON as it is (held to the raw editor's checks), or a
 * subtitle file's words in place of `base`'s.
 */
export async function importFile(file: File, base: Transcript): Promise<Parsed> {
  const text = await file.text();
  // A byte order mark is whitespace to trimStart.
  if (text.trimStart().startsWith("{")) return parseTranscript(text, base);
  try {
    const transcript = await readSubtitles(file, { ...base, language_detection: "manual" });
    const words = transcript.segments.reduce((n, s) => n + s.words.length, 0);
    return { ok: true, transcript, words };
  } catch {
    return { ok: false, code: "format" };
  }
}
