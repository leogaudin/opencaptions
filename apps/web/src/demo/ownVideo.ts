/**
 * A visitor's own video in the demo: read, transcribed and played in the page, never uploaded.
 * It becomes a project as the sample clips do, one that exists nowhere but here.
 */
import type { Transcript } from "@/types";
import { type ClipProject, projectOf } from "./clips";
import type { FromWorker } from "./transcribe.worker";

/** Longer than a reel, and short enough to be held in memory. */
export const LONGEST_MINUTES = 3;

/** The speech model needs a graphics card, and is too large a download for a phone. */
export const canTranscribe = (): boolean =>
  "gpu" in navigator && window.matchMedia("(pointer: fine)").matches;

export type OwnVideoProblem = "unreadable" | "too-long" | "no-words" | "failed";

export class OwnVideoError extends Error {
  constructor(readonly problem: OwnVideoProblem) {
    super(problem);
  }
}

export type Progress = { step: "downloading"; percent: number } | { step: "listening" };

function measure(url: string): Promise<{ width: number; height: number; duration: number }> {
  return new Promise((resolve, reject) => {
    const video = document.createElement("video");
    video.preload = "metadata";
    video.onloadedmetadata = () => {
      const { videoWidth: width, videoHeight: height, duration } = video;
      // A file with sound only opens as a video of no size.
      if (width && height) resolve({ width, height, duration });
      else reject(new OwnVideoError("unreadable"));
    };
    video.onerror = () => reject(new OwnVideoError("unreadable"));
    video.src = url;
  });
}

/** The sound as the speech model takes it: one channel, 16,000 samples a second. */
async function soundOf(file: File): Promise<Float32Array> {
  const decoder = new OfflineAudioContext(1, 1, 16_000);
  const sound = await decoder.decodeAudioData(await file.arrayBuffer()).catch(() => {
    throw new OwnVideoError("unreadable");
  });
  const mixer = new OfflineAudioContext(1, sound.length, 16_000);
  const source = new AudioBufferSourceNode(mixer, { buffer: sound });
  source.connect(mixer.destination);
  source.start();
  return (await mixer.startRendering()).getChannelData(0);
}

type Words = Extract<FromWorker, { type: "words" }>["words"];

function listen(
  audio: Float32Array,
  language: string,
  onProgress: (progress: Progress) => void,
): Promise<Words> {
  const worker = new Worker(new URL("./transcribe.worker.ts", import.meta.url), { type: "module" });
  return new Promise<Words>((resolve, reject) => {
    worker.onerror = () => reject(new OwnVideoError("failed"));
    worker.onmessage = ({ data }: MessageEvent<FromWorker>) => {
      if (data.type === "download") onProgress({ step: "downloading", percent: data.percent });
      else if (data.type === "listening") onProgress({ step: "listening" });
      else if (data.type === "words") resolve(data.words);
      else reject(new OwnVideoError("failed"));
    };
    worker.postMessage({ audio, language }, [audio.buffer]);
  }).finally(() => worker.terminate());
}

export async function openOwnVideo(
  file: File,
  language: string,
  onProgress: (progress: Progress) => void,
): Promise<ClipProject> {
  // The address is the project's id too (sources.ts). It lasts as long as the page: the player keeps using it.
  const url = URL.createObjectURL(file);
  try {
    const { width, height, duration } = await measure(url);
    if (duration > LONGEST_MINUTES * 60) throw new OwnVideoError("too-long");
    const words = await listen(await soundOf(file), language, onProgress);
    if (words.length === 0) throw new OwnVideoError("no-words");
    const transcript: Transcript = {
      schema_version: 1,
      language_detection: "manual",
      language,
      duration,
      segments: [
        {
          id: "1",
          start: words[0]?.start ?? 0,
          end: words[words.length - 1]?.end ?? duration,
          text: words.map((w) => w.text).join(" "),
          words: words.map((w) => ({ ...w, confidence: 1 })),
        },
      ],
    };
    return projectOf(
      { id: url, label: file.name, video: file.name, width, height, duration, fps: 30 },
      transcript,
    );
  } catch (error) {
    URL.revokeObjectURL(url);
    throw error;
  }
}
