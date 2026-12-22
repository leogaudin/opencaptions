/**
 * Captioning on this computer, without a server: the word grouping and the window cutting held to
 * what the server does, the output size as the API decides it, and a real save through FFmpeg
 * with captions given (the speech model is not downloaded here).
 */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { copyFile, mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import type { SaveOptions } from "../src/captions.ts";
import { fallbackFonts, Scene, type Word } from "../src/engine.ts";
import { geometry, localCaptioner } from "../src/local/index.ts";
import { probe } from "../src/local/media.ts";
import { deletePreset, savedPresets, savePreset } from "../src/local/presets.ts";
import {
  chooseModel,
  decodeWindow,
  MODEL,
  OMNILINGUAL,
  spans,
  windows,
} from "../src/local/transcribe.ts";
import { LOOKS, type Look } from "../src/looks.ts";

const CLIP = new URL("../../web/tests/e2e/fixtures/blank-4s.webm", import.meta.url);
const quiet = () => {};

test("without a server, saved presets are kept in the configuration folder", async () => {
  process.env.XDG_CONFIG_HOME = await mkdtemp(join(tmpdir(), "opencaptions-config-"));
  const style = LOOKS[1]?.config as Look["config"];
  assert.deepEqual(await savedPresets(), []);
  const saved = await savePreset("Reels", style);
  await assert.rejects(savePreset("reels", style), /already a look/);
  assert.deepEqual(await savedPresets(), [saved]);
  await deletePreset("Reels");
  assert.deepEqual(await savedPresets(), []);
});

test("Parakeet's languages are the shared list the server and the app hold too", async () => {
  const shared = new URL("../../engine/testdata/parakeet-languages.json", import.meta.url);
  const languages = JSON.parse(await readFile(shared, "utf8")) as string[];
  assert.deepEqual([...MODEL.languages].sort(), [...languages].sort());
});

test("a language Parakeet does not cover goes to Omnilingual, unless Parakeet was named", () => {
  assert.equal(chooseModel(undefined, "auto"), MODEL);
  assert.equal(chooseModel(undefined, "fr"), MODEL);
  assert.equal(chooseModel(undefined, "ha"), OMNILINGUAL);
  assert.equal(chooseModel("omnilingual", "fr"), OMNILINGUAL);
  assert.throws(() => chooseModel("parakeet-ultra", "ja"), /covers 25 European languages/);
  assert.throws(() => chooseModel("large-v3-turbo", "en"), /OPENCAPTIONS_URL/);
});

test("Omnilingual is the server's, at the same pinned commit", async () => {
  const models = await readFile(
    new URL("../../api/app/services/asr_models.py", import.meta.url),
    "utf8",
  );
  assert.ok(models.includes(`repo="${OMNILINGUAL.repo}"`));
  assert.ok(models.includes(`revision="${OMNILINGUAL.revision}"`));
});

test("a CTC model's pieces last until the next one starts, at most 0.3 s, as on the server", () => {
  const got = spans([0, 0.06, 0.12, 2]);
  assert.deepEqual(
    got.map((d) => Math.round(d * 100) / 100),
    [0.06, 0.06, 0.3, 0.3],
  );
  assert.deepEqual(spans([]), []);
});

test("windows are the shared cases, as the server cuts them", async () => {
  const shared = new URL("../../engine/testdata/windows.json", import.meta.url);
  const { cases } = JSON.parse(await readFile(shared, "utf8")) as {
    cases: { name: string; audio: [string, number][]; max_s: number; cuts: number[][] }[];
  };
  for (const c of cases) {
    const parts = c.audio.map(([kind, seconds]) => {
      const piece = new Float32Array(Math.floor(seconds * 16_000));
      if (kind === "tone") {
        for (let i = 0; i < piece.length; i++)
          piece[i] = 0.1 * Math.sin((2 * Math.PI * 220 * i) / 16_000);
      }
      return piece;
    });
    const samples = new Float32Array(parts.reduce((n, p) => n + p.length, 0));
    let at = 0;
    for (const part of parts) {
      samples.set(part, at);
      at += part.length;
    }
    assert.deepEqual(windows(samples, c.max_s), c.cuts, c.name);
  }
});

/** Speech-loud noise, with the quiet stretches given in seconds. */
function audio(seconds: number, quietAt: [number, number][]): Float32Array {
  const samples = new Float32Array(seconds * 16_000);
  for (let i = 0; i < samples.length; i++) {
    const t = i / 16_000;
    samples[i] = quietAt.some(([a, b]) => t >= a && t < b) ? 0 : Math.sin(i / 3) * 0.3;
  }
  return samples;
}

test("windows are cut at the quietest moment near their end, and cover everything", () => {
  const samples = audio(50, [[17, 17.5]]);
  const cuts = windows(samples, 20);
  assert.equal(cuts[0]?.[0], 0);
  assert.equal(cuts.at(-1)?.[1], samples.length);
  for (let i = 1; i < cuts.length; i++) assert.equal(cuts[i]?.[0], cuts[i - 1]?.[1]);
  const first = (cuts[0]?.[1] ?? 0) / 16_000;
  assert.ok(first >= 17 && first < 17.5, `cut in the pause, at ${first}s`);
  assert.ok(cuts.every(([a, b]) => b - a <= 20 * 16_000));
});

test("a window that comes back empty though it is not quiet is decoded again in halves", async () => {
  const samples = audio(12, [[6, 6.2]]);
  const calls: number[] = [];
  const decode = async (window: Float32Array): Promise<Word[]> => {
    calls.push(window.length / 16_000);
    const word = { text: "word", start: 0.1, end: 0.4, confidence: 0.9 };
    return window.length === samples.length ? [] : [word];
  };
  const words = await decodeWindow(decode, samples, 10);
  assert.equal(calls.length, 3, "the window, then its halves");
  assert.equal(words.length, 2);
  assert.ok(Math.abs((words[0]?.start ?? 0) - 10.1) < 1e-6, "timed from the start of the audio");
  assert.ok((words[1]?.start ?? 0) > 15, "the second half's word after the cut");
  assert.deepEqual(
    await decodeWindow(async () => [], audio(12, [[0, 12]]), 0),
    [],
    "silence is not retried",
  );
});

test("the output's size and frame rate are the shared cases, as the server decides them", async () => {
  const shared = new URL("../../engine/testdata/output-sizes.json", import.meta.url);
  const { cases } = JSON.parse(await readFile(shared, "utf8")) as {
    cases: {
      name: string;
      source: [number, number, number];
      resolution: SaveOptions["resolution"];
      frame_rate: SaveOptions["frame_rate"];
      expected: [number, number, number];
    }[];
  };
  for (const c of cases) {
    const [width, height, fps] = c.source;
    const out = geometry({ width, height, fps }, c);
    assert.deepEqual([out.width, out.height, out.fps], c.expected, c.name);
  }
});

test("a video is captioned on this computer, fixed and saved again, beside the source", async () => {
  const folder = await mkdtemp(join(tmpdir(), "opencaptions-local-"));
  const source = join(folder, "clip.webm");
  await copyFile(CLIP, source);
  // Captions from a subtitle file, its cues within the 4 s clip.
  const given = join(folder, "given.srt");
  await writeFile(
    given,
    "1\n00:00:00,500 --> 00:00:01,500\none two\n\n2\n00:00:02,000 --> 00:00:03,000\nthree four\n",
  );
  const captioner = localCaptioner();
  const result = await captioner.caption(
    { source, look: "Bold", transcript: given, language: "en", resolution: "720" },
    quiet,
  );
  assert.ok(result.done);
  assert.equal(result.project_id, join(folder, "clip.opencaptions.json"));
  assert.equal(result.output, join(folder, "clip.captioned.mp4"));
  const saved = await probe(result.output);
  assert.equal(Math.min(saved.width, saved.height), 720);
  assert.equal((await readFile(result.output)).subarray(4, 8).toString(), "ftyp");

  const { words } = await captioner.readTranscript(result.project_id);
  assert.deepEqual(
    words.map((w) => w.text),
    ["one", "two", "three", "four"],
  );
  await captioner.fixWords(result.project_id, [{ index: 2, count: 2, text: "threefour" }]);
  const style = await captioner.setStyle(result.project_id, undefined, { position_y: 0.5 });
  assert.equal(style.position_y, 0.5);
  assert.equal(style.font, "Montserrat", "the look's settings stay");

  const green = await captioner.save(
    result.project_id,
    { captions_only: true, format: "mov" },
    quiet,
  );
  assert.ok(green.done);
  assert.equal(green.output, join(folder, "clip.captions.mov"));
  const streams = execFileSync("ffprobe", [
    "-v",
    "error",
    "-show_entries",
    "stream=codec_name",
    "-of",
    "csv=p=0",
    green.output,
  ])
    .toString()
    .trim();
  assert.equal(streams, "prores", "the captions alone, with no sound");

  const srt = await captioner.exportSubtitles(result.project_id, "srt");
  assert.equal(srt, join(folder, "clip.captioned.srt"), "named as the server names it");
  assert.match(await readFile(srt, "utf8"), /threefour/);
});

test("words the bundled faces lack are drawn with the families every side fetches", async () => {
  const shared = new URL("../../engine/testdata/script_fonts.json", import.meta.url);
  const cases = JSON.parse(await readFile(shared, "utf8")) as {
    words: string[];
    language: string;
    families: string[];
  }[];
  for (const c of cases) {
    const words = c.words.map((text, i) => ({ text, start: i, end: i + 1, confidence: 1 }));
    const transcript = {
      schema_version: 1,
      language: c.language,
      language_detection: "manual" as const,
      duration: words.length,
      segments: [{ id: "s", start: 0, end: words.length, text: c.words.join(" "), words }],
    };
    assert.deepEqual(await fallbackFonts(transcript), c.families, c.words.join(" "));
  }
});

test("a look that blends is laid over the video as the shared cases say, through FFmpeg", async () => {
  const shared = new URL("../../engine/testdata/blends.json", import.meta.url);
  const { cases } = JSON.parse(await readFile(shared, "utf8")) as {
    cases: {
      blend: Look["config"]["blend"];
      video: number[];
      caption: number[];
      expected: number[];
    }[];
  };
  const folder = await mkdtemp(join(tmpdir(), "opencaptions-blend-"));
  const output = join(folder, "out.mp4");
  const hex = (rgb: number[]) => rgb.map((v) => v.toString(16).padStart(2, "0")).join("");
  for (const c of cases) {
    const scene = await Scene.create({
      transcript: {
        schema_version: 1,
        language: "en",
        language_detection: "manual",
        duration: 1,
        segments: [
          {
            id: "s",
            start: 0,
            end: 1,
            text: "blend",
            words: [{ text: "blend", start: 0, end: 1, confidence: 1 }],
          },
        ],
      },
      style: { ...LOOKS[0]!.config, blend: c.blend },
      width: 64,
      height: 64,
      caption_offset_ms: 0,
      fallback_fonts: [],
    });
    // The plan the server runs, over a picture of one colour, with every pixel of its band the case's
    // caption pixel: what is tested is how the captions are laid, not how they are drawn.
    const plan = scene.plan({
      source: `color=c=0x${hex(c.video)}:s=64x64:r=1,format=gbrp`,
      source_options: ["-f", "lavfi"],
      output,
      source_transfer: "",
      duration: 1,
      fps: 1,
      codec: "h264",
      crf: 15,
      pro_res_profile: null,
      background: "video",
    });
    scene.free();
    const [bx, by, bw, bh] = plan.band;
    const band = Buffer.alloc(bw * bh * 4);
    for (let i = 0; i < band.length; i += 4) band.set(c.caption, i);
    execFileSync("ffmpeg", plan.args, { input: band });
    const frame = execFileSync("ffmpeg", [
      ...["-v", "error", "-i", output, "-frames:v", "1"],
      ...["-vf", "scale=in_color_matrix=bt709:in_range=tv,format=rgb24", "-f", "rawvideo", "-"],
    ]);
    const at = ((by + (bh >> 1)) * 64 + bx + (bw >> 1)) * 3;
    const got = [...frame.subarray(at, at + 3)];
    const off = Math.max(...got.map((v, i) => Math.abs(v - c.expected[i]!)));
    assert.ok(off <= 4, `${c.blend} ${c.video} ${c.caption}: ${got}, not ${c.expected}`);
  }
});

test("transparent captions are saved alone with their alpha, in every format that carries one", async () => {
  const folder = await mkdtemp(join(tmpdir(), "opencaptions-clear-"));
  const source = join(folder, "clip.webm");
  await copyFile(CLIP, source);
  const given = join(folder, "given.srt");
  await writeFile(given, "1\n00:00:00,000 --> 00:00:03,000\nclear\n");
  const captioner = localCaptioner();
  const done = await captioner.caption(
    { source, look: "Bold", transcript: given, language: "en", transparent: true },
    quiet,
  );
  assert.ok(done.done);
  assert.equal(done.output, join(folder, "clip.captions.mov"), "MOV, as MP4 has no alpha");
  const webm = await captioner.save(done.project_id, { transparent: true, format: "webm" }, quiet);
  assert.ok(webm.done);
  for (const file of [done.output, webm.output]) {
    const alpha = execFileSync("ffmpeg", [
      ...["-v", "error", ...(file.endsWith(".webm") ? ["-c:v", "libvpx-vp9"] : []), "-i", file],
      ...["-ss", "1", "-frames:v", "1", "-vf", "alphaextract,format=gray", "-f", "rawvideo", "-"],
    ]);
    assert.equal(alpha[0], 0, `${file}: clear in the corner`);
    assert.ok(Math.max(...alpha) > 200, `${file}: the captions are there`);
    assert.ok(
      alpha.length > 0 &&
        !execFileSync("ffprobe", ["-v", "error", "-show_streams", file]).includes(
          "codec_type=audio",
        ),
    );
  }
  await assert.rejects(
    captioner.save(done.project_id, { transparent: true, format: "mp4" }, quiet),
  );
});

test("without a server a link is refused, and a model it does not have is named", async () => {
  await assert.rejects(
    localCaptioner().caption({ source: "https://example.com/v.mp4" }, quiet),
    /download it first/,
  );
  const folder = await mkdtemp(join(tmpdir(), "opencaptions-local-"));
  const source = join(folder, "clip.webm");
  await copyFile(CLIP, source);
  await assert.rejects(
    localCaptioner().caption({ source, model: "large-v3-turbo" }, quiet),
    /parakeet-ultra/,
  );
});
