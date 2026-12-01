/**
 * Transcription on this computer: Parakeet Ultra, the server's own default model and the same
 * pinned files, run by sherpa-onnx. The audio is cut into windows as the server cuts it
 * (`apps/api/app/transcription/chunking.py`), and the model's pieces are made into words and
 * segments by the transcript crate (`apps/engine/transcript`), as on the iPhone; the server's
 * `sherpa.py` mirrors it.
 */
import { createWriteStream } from "node:fs";
import { mkdir, rename, rm, stat } from "node:fs/promises";
import { createRequire } from "node:module";
import { availableParallelism } from "node:os";
import { join } from "node:path";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";
import type { ReadableStream as WebStream } from "node:stream/web";
import type { Progress } from "../captions.ts";
import { OpenCaptionsError, type Transcript } from "../client.ts";
import { loudness, segmentsFromWords, type Word, wordsFromTokens } from "../engine.ts";
import { cacheDir } from "./cache.ts";
import { audioSamples } from "./media.ts";

const SAMPLE_RATE = 16_000;
/** Loudness is judged on 50 ms frames. */
const FRAME = SAMPLE_RATE / 20;
/** The part of a window, from its start, in which the cut is looked for. */
const CUT_FROM = 0.6;
/** Below this mean level (dBFS) a window is silence for the retry's purposes. */
const QUIET_DB = -55;
/** The shortest piece an empty window is split into. */
const MIN_RETRY_S = 4;
const WINDOW_S = 20;

/** The model, as `apps/api/app/services/asr_models.py` pins it. */
export const MODEL = {
  id: "parakeet-ultra",
  repo: "leogaudin/sherpa-onnx-nemo-parakeet-ultra-int8",
  revision: "f7bc472677ff70be95cdb0ef9df509fee6f5ec0b",
  files: ["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"],
  languages: new Set(
    "bg hr cs da nl en et fi fr de el hu it lv lt mt pl pt ro ru sk sl es sv uk".split(" "),
  ),
};

/** The level of every 50 ms frame, in dBFS. */
function frameLevels(samples: Float32Array): Float64Array {
  const levels = new Float64Array(Math.floor(samples.length / FRAME));
  for (let f = 0; f < levels.length; f++) {
    let sum = 0;
    for (let i = f * FRAME; i < (f + 1) * FRAME; i++) sum += (samples[i] ?? 0) ** 2;
    levels[f] = 10 * Math.log10(sum / FRAME + 1e-12);
  }
  return levels;
}

/** The frame in [first, last) with the lowest level; the latest one if several tie. */
function quietestCut(levels: Float64Array, first: number, last: number): number {
  let best = first;
  for (let f = first; f < last; f++) if ((levels[f] ?? 0) <= (levels[best] ?? 0)) best = f;
  return best;
}

/** Consecutive [start, end) sample ranges covering the audio, none longer than `maxS`. */
export function windows(samples: Float32Array, maxS: number): [number, number][] {
  const longest = Math.floor((maxS * SAMPLE_RATE) / FRAME);
  const levels = frameLevels(samples);
  const out: [number, number][] = [];
  let start = 0;
  while (start < samples.length) {
    const endFrame = Math.floor(start / FRAME) + longest;
    if (endFrame * FRAME >= samples.length) {
      out.push([start, samples.length]);
      break;
    }
    const first = Math.floor(start / FRAME) + Math.max(1, Math.floor(longest * CUT_FROM));
    const cut = quietestCut(levels, first, endFrame) * FRAME;
    out.push([start, cut]);
    start = cut;
  }
  return out;
}

function isQuiet(samples: Float32Array): boolean {
  const levels = frameLevels(samples);
  return levels.length === 0 || levels.reduce((a, b) => a + b, 0) / levels.length < QUIET_DB;
}

/**
 * Words for a window, timed from the start of the audio. A window that yields nothing though it
 * is not quiet is split at its quietest point near the middle and each half decoded alone.
 */
export async function decodeWindow(
  decode: (samples: Float32Array) => Promise<Word[]>,
  samples: Float32Array,
  offset: number,
): Promise<Word[]> {
  const words = (await decode(samples)).map(
    (w): Word => ({ ...w, start: offset + w.start, end: offset + w.end }),
  );
  if (words.length || samples.length < 2 * MIN_RETRY_S * SAMPLE_RATE || isQuiet(samples)) {
    return words;
  }
  const levels = frameLevels(samples);
  const middle = Math.floor(levels.length / 2);
  const spread = Math.max(1, Math.floor(levels.length / 5));
  const cut = quietestCut(levels, middle - spread, middle + spread) * FRAME;
  return [
    ...(await decodeWindow(decode, samples.subarray(0, cut), offset)),
    ...(await decodeWindow(decode, samples.subarray(cut), offset + cut / SAMPLE_RATE)),
  ];
}

/** The model's files in the cache, fetched once with progress. Returns the folder. */
async function modelFolder(progress: Progress): Promise<string> {
  const folder = join(cacheDir(), "models", MODEL.id, MODEL.revision);
  await mkdir(folder, { recursive: true });
  for (const [i, file] of MODEL.files.entries()) {
    const path = join(folder, file);
    if (await stat(path).catch(() => undefined)) continue;
    const url = `https://huggingface.co/${MODEL.repo}/resolve/${MODEL.revision}/${file}`;
    const response = await fetch(url);
    if (!response.ok || !response.body) {
      throw new OpenCaptionsError(`Could not download the speech model (${response.status}).`);
    }
    const size = Number(response.headers.get("content-length")) || 0;
    let got = 0;
    const counted = Readable.fromWeb(response.body as WebStream<Uint8Array>);
    counted.on("data", (chunk: Buffer) => {
      got += chunk.length;
      if (size) {
        progress(
          (i + got / size) / MODEL.files.length,
          `Downloading the speech model, once (${Math.round(got / 1e6)} of ${Math.round(size / 1e6)} MB)`,
        );
      }
    });
    try {
      await pipeline(counted, createWriteStream(`${path}.part`));
      await rename(`${path}.part`, path);
    } catch (error) {
      await rm(`${path}.part`, { force: true });
      throw error;
    }
  }
  return folder;
}

interface SherpaResult {
  tokens: string[];
  timestamps: number[];
  durations: number[];
  ys_log_probs: number[];
}

interface Recognizer {
  createStream(): {
    acceptWaveform(wave: { sampleRate: number; samples: Float32Array }): void;
  };
  decode(stream: unknown): void;
  getResult(stream: unknown): SherpaResult;
}

function recognizer(folder: string): Recognizer {
  let sherpa: { OfflineRecognizer: new (config: unknown) => Recognizer };
  try {
    sherpa = createRequire(import.meta.url)("sherpa-onnx-node");
  } catch (error) {
    const why = String(error instanceof Error ? error.message : error).split("\n")[0];
    throw new OpenCaptionsError(
      `sherpa-onnx, which runs the speech model, could not be loaded (${why}). Reinstall the ` +
        "package, or set OPENCAPTIONS_URL and OPENCAPTIONS_KEY to transcribe on an OpenCaptions server.",
    );
  }
  return new sherpa.OfflineRecognizer({
    featConfig: { sampleRate: SAMPLE_RATE, featureDim: 80 },
    modelConfig: {
      transducer: {
        encoder: join(folder, "encoder.int8.onnx"),
        decoder: join(folder, "decoder.int8.onnx"),
        joiner: join(folder, "joiner.int8.onnx"),
      },
      tokens: join(folder, "tokens.txt"),
      modelType: "nemo_transducer",
      numThreads: availableParallelism(),
    },
  });
}

export async function transcribe(
  source: string,
  request: { language?: string; model?: string },
  progress: Progress,
): Promise<Transcript> {
  if (request.model && request.model !== MODEL.id) {
    throw new OpenCaptionsError(
      `Without a server, the speech model is ${MODEL.id}. For ${request.model}, set ` +
        "OPENCAPTIONS_URL and OPENCAPTIONS_KEY to use an OpenCaptions server.",
    );
  }
  const language = request.language ?? "auto";
  if (language !== "auto" && !MODEL.languages.has(language)) {
    throw new OpenCaptionsError(
      `${MODEL.id} does not transcribe ${language}: it covers 25 European languages. Use an ` +
        "OpenCaptions server with a Whisper model for this one.",
    );
  }
  const folder = await modelFolder(progress);
  progress(0, "Reading the sound");
  const samples = await audioSamples(source);
  const model = recognizer(folder);
  const decode = (window: Float32Array): Promise<Word[]> => {
    const stream = model.createStream();
    stream.acceptWaveform({ sampleRate: SAMPLE_RATE, samples: window });
    model.decode(stream);
    const r = model.getResult(stream);
    return wordsFromTokens(
      r.tokens.map((text, i) => {
        const start = r.timestamps[i] ?? 0;
        const end = start + (r.durations[i] ?? 0);
        return { text, start, end, confidence: Math.exp(r.ys_log_probs[i] ?? 0) };
      }),
    );
  };
  const duration = samples.length / SAMPLE_RATE;
  const words: Word[] = [];
  for (const [start, end] of windows(samples, WINDOW_S)) {
    const window = samples.subarray(start, end);
    for (const word of await decodeWindow(decode, window, start / SAMPLE_RATE)) {
      words.push({ ...word, end: Math.min(word.end, duration) });
    }
    progress(
      end / samples.length,
      `Transcribed ${(end / SAMPLE_RATE).toFixed(1)}s of ${duration.toFixed(1)}s`,
    );
  }
  const transcript = {
    schema_version: 1,
    language: language === "auto" ? "en" : language,
    language_detection: language === "auto" ? "auto" : "manual",
    duration,
    segments: await segmentsFromWords(words),
  } as Transcript;
  // Measured from the same sound, on the same clock, for the pulse look.
  return { ...transcript, loudness: await loudness(samples, SAMPLE_RATE, transcript) };
}
