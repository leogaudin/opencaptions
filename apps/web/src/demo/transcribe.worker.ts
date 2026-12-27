/** Whisper in the visitor's browser, on its graphics card: the sound goes in, timed words come out. */
import { pipeline } from "@huggingface/transformers";

/** What the model gives for a word. The last one of a sound cut short has no end. */
interface Heard {
  text: string;
  timestamp: [number, number | null];
}

export type FromWorker =
  | { type: "download"; percent: number }
  | { type: "listening" }
  | { type: "words"; words: { text: string; start: number; end: number }[] }
  | { type: "failed" };

const tell = (message: FromWorker): void => self.postMessage(message);

async function transcribe(audio: Float32Array, language: string): Promise<void> {
  const listen = await pipeline(
    "automatic-speech-recognition",
    "onnx-community/whisper-base_timestamped",
    {
      device: "webgpu",
      dtype: { encoder_model: "fp32", decoder_model_merged: "q4" },
      progress_callback: (p) => {
        if (p.status === "progress_total") tell({ type: "download", percent: p.progress });
      },
    },
  );
  tell({ type: "listening" });
  const { chunks = [] } = await listen(audio, {
    language,
    return_timestamps: "word",
    chunk_length_s: 30,
    stride_length_s: 5,
  });
  const words = chunks.map(({ text, timestamp: [start, end] }: Heard) => ({
    text: text.trim(),
    start,
    end: end ?? start + 0.3,
  }));
  tell({ type: "words", words: words.filter((w) => w.text) });
}

self.onmessage = ({ data }: MessageEvent<{ audio: Float32Array; language: string }>) => {
  transcribe(data.audio, data.language).catch(() => tell({ type: "failed" }));
};
