import assert from "node:assert/strict";
import { mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, beforeEach, test } from "node:test";
import { applyFixes, startingStyle, styled } from "../src/captions.ts";
import {
  api,
  connectionFromEnv,
  OpenCaptionsError,
  type StyleConfig,
  type Transcript,
} from "../src/client.ts";
import { findLook, LOOKS } from "../src/looks.ts";
import {
  captionVideo,
  exportSubtitles,
  fixWords,
  readTranscript,
  replaceWords,
  resume,
  saveVideo,
  setStyle,
} from "../src/server.ts";
import { type Fake, KEY, startFake } from "./fake-server.ts";

process.env.OPENCAPTIONS_POLL_MS = "5";

let fake: Fake;
let folder: string;
let video: string;
const quiet = () => {};

before(async () => {
  fake = await startFake();
  folder = await mkdtemp(join(tmpdir(), "opencaptions-"));
  video = join(folder, "reel.mp4");
  await writeFile(video, "not really a video");
});
after(() => fake.close());
beforeEach(() => {
  fake.jobs.takes = 2;
  fake.jobs.fails = undefined;
});

const client = () => api({ url: fake.url, key: KEY });

test("a video is sent, transcribed, styled and saved next to itself", async () => {
  const seen: number[] = [];
  const result = await captionVideo(
    client(),
    { source: video, look: "Bold", style: { position_y: 0.7 }, language: "fr" },
    (fraction) => seen.push(fraction),
  );
  assert.equal(result.done, true);
  assert.ok(result.done);
  assert.equal(result.output, join(folder, "reel.captioned.mp4"));
  assert.match(
    await readFile(result.output, "utf8"),
    /^VIDEO mp4 \?resolution=original&frame_rate=original&background=video/,
  );
  const project = fake.projects.get(result.project_id);
  assert.deepEqual(project?.upload, { name: "reel.mp4", size: 18 });
  assert.equal(project?.title, "reel");
  assert.deepEqual(project?.style_config, { ...findLook("bold").config, position_y: 0.7 });
  assert.ok(
    seen.some((f) => f > 0 && f < 1),
    "progress was reported along the way",
  );
});

test("captions only, in another format and at another size, go where they are asked to", async () => {
  const output = join(folder, "layer.mov");
  const result = await captionVideo(
    client(),
    { source: video, format: "mov", resolution: "1080", captions_only: true, output },
    quiet,
  );
  assert.ok(result.done);
  assert.equal(result.output, output);
  assert.match(
    await readFile(output, "utf8"),
    /^VIDEO mov \?resolution=1080&frame_rate=original&background=green/,
  );
});

test("transparent captions are saved alone, as MOV unless another format is asked for", async () => {
  const result = await captionVideo(client(), { source: video, transparent: true }, quiet);
  assert.ok(result.done);
  assert.equal(result.output, join(folder, "reel.captions.mov"));
  assert.match(
    await readFile(result.output, "utf8"),
    /^VIDEO mov \?resolution=original&frame_rate=original&background=transparent/,
  );
});

test("an older server is asked for green as it knows, and is not asked for what it cannot do", async () => {
  const result = await captionVideo(client(), { source: video, captions_only: true }, quiet);
  assert.ok(result.done);
  assert.match(await readFile(result.output, "utf8"), /green_screen=true/);
  fake.older.server = true;
  try {
    await assert.rejects(
      saveVideo(client(), result.project_id, { transparent: true, stem: "x" }, quiet),
      /over nothing as mov/,
    );
  } finally {
    fake.older.server = false;
  }
});

test("a given transcript is used instead of transcribing", async () => {
  fake.jobs.fails = "transcribing must not happen";
  fake.jobs.takes = 0;
  const transcript: Transcript = {
    schema_version: 1,
    language: "en",
    language_detection: "manual",
    duration: 1,
    segments: [],
  };
  const json = join(folder, "given.json");
  await writeFile(json, JSON.stringify(transcript));
  await assert.rejects(
    captionVideo(client(), { source: video, transcript: json }, quiet),
    /must not happen/,
  );
  assert.deepEqual(fake.patches.at(-1)?.body.transcript, transcript);

  // A subtitle file's cues, timed within the video (4 s on the stand-in).
  const srt = join(folder, "given.srt");
  await writeFile(
    srt,
    "1\n00:00:01,000 --> 00:00:02,000\nhi there\n\n2\n00:00:09,000 --> 00:00:10,000\nlate\n",
  );
  await assert.rejects(
    captionVideo(client(), { source: video, transcript: srt, language: "fr" }, quiet),
    /must not happen/,
  );
  const sent = fake.patches.at(-1)?.body.transcript as Transcript;
  assert.deepEqual(
    sent.segments.flatMap((s) => s.words.map((w) => w.text)),
    ["hi", "there"],
  );
  assert.equal(sent.language, "fr");
  assert.equal(sent.duration, 4);

  await writeFile(srt, "not subtitles");
  await assert.rejects(
    captionVideo(client(), { source: video, transcript: srt }, quiet),
    /No captions could be read/,
  );
});

test("a link is sent as a link, and the video is saved in the working folder", async () => {
  const here = process.cwd();
  process.chdir(folder);
  try {
    const result = await captionVideo(
      client(),
      { source: "https://example.com/clips/talk.mp4" },
      quiet,
    );
    assert.ok(result.done);
    assert.equal(result.output, join(folder, "talk.captioned.mp4"));
    assert.equal(
      fake.projects.get(result.project_id)?.video_url,
      "https://example.com/clips/talk.mp4",
    );
  } finally {
    process.chdir(here);
  }
});

test("a job that outlasts the wait hands back a ticket, and the ticket finishes it", async () => {
  fake.jobs.takes = 50;
  const first = await captionVideo(client(), { source: video }, quiet, Date.now() + 30);
  assert.equal(first.done, false);
  assert.ok(!first.done);
  assert.equal(first.ticket.step, "transcribe");
  fake.jobs.takes = 0;
  const done = await resume(client(), JSON.parse(JSON.stringify(first.ticket)), quiet);
  assert.ok(done.done);
  assert.equal(done.output, join(folder, "reel.captioned.mp4"));
});

test("a job that fails says why", async () => {
  fake.jobs.fails = "The speech model could not be loaded";
  await assert.rejects(captionVideo(client(), { source: video }, quiet), {
    name: "Error",
    message: "The speech model could not be loaded",
  });
});

test("a refused key, a missing file and an unknown look are said plainly", async () => {
  const wrong = api({ url: fake.url, key: "oc_wrong" });
  await assert.rejects(captionVideo(wrong, { source: video }, quiet), /refused the key/);
  await assert.rejects(
    captionVideo(client(), { source: join(folder, "nope.mp4") }, quiet),
    /no video at/,
  );
  await assert.rejects(
    captionVideo(client(), { source: video, look: "Sparkly" }, quiet),
    /no look called "Sparkly".*Purple Punch/,
  );
});

test("a server that is not there is named", async () => {
  const gone = api({ url: "http://127.0.0.1:9", key: KEY });
  await assert.rejects(captionVideo(gone, { source: video }, quiet), (error: unknown) => {
    assert.ok(error instanceof OpenCaptionsError);
    assert.match(error.message, /Cannot reach OpenCaptions at http:\/\/127\.0\.0\.1:9/);
    return true;
  });
});

test("the key comes from the environment, and its absence says where to get one", () => {
  assert.deepEqual(connectionFromEnv({ OPENCAPTIONS_KEY: "oc_x" }), {
    url: "http://localhost:5173",
    key: "oc_x",
  });
  assert.deepEqual(
    connectionFromEnv({ OPENCAPTIONS_KEY: "oc_x", OPENCAPTIONS_URL: "https://c.example/" }).url,
    "https://c.example",
  );
  assert.throws(() => connectionFromEnv({}), /Account page/);
});

test("words are read as captioned, and fixed through the engine", async () => {
  const result = await captionVideo(client(), { source: video }, quiet);
  assert.ok(result.done);
  const { lines, words } = await readTranscript(client(), result.project_id);
  assert.deepEqual(
    words.map((w) => w.text),
    ["one", "two", "three.", "Four"],
  );
  assert.equal(lines.map((l) => l.text).join(" "), "one two three. Four");
  assert.equal(
    await fixWords(client(), result.project_id, [
      { index: 1, text: "TWO" },
      { index: 3, text: "" },
    ]),
    2,
  );
  const after = await readTranscript(client(), result.project_id);
  assert.deepEqual(
    after.words.map((w) => w.text),
    ["one", "TWO", "three."],
  );
});

test("a word heard wrong everywhere is put right in one call, and a missing one changes nothing", async () => {
  const result = await captionVideo(client(), { source: video }, quiet);
  assert.ok(result.done);
  assert.equal(await replaceWords(client(), result.project_id, "THREE", "3"), 1);
  assert.equal(await replaceWords(client(), result.project_id, "zebra", "x"), 0);
  assert.equal(
    await replaceWords(client(), result.project_id, "ONE", "1", true),
    0,
    "case matched",
  );
  const after = await readTranscript(client(), result.project_id);
  assert.deepEqual(
    after.words.map((w) => w.text),
    ["one", "two", "3.", "Four"],
  );
  await assert.rejects(replaceWords(client(), result.project_id, " ", "x"), OpenCaptionsError);
});

test("words heard apart are joined into one that spans them", async () => {
  const result = await captionVideo(client(), { source: video }, quiet);
  assert.ok(result.done);
  await fixWords(client(), result.project_id, [
    { index: 2, text: "threefour", count: 2 },
    { index: 0, text: "uno" },
  ]);
  const transcript = fake.projects.get(result.project_id)?.transcript as {
    segments: { words: { text: string; start: number; end: number }[] }[];
  };
  assert.deepEqual(
    transcript.segments.flatMap((s) => s.words).map((w) => [w.text, w.start, w.end]),
    [
      ["uno", 0.5, 0.9],
      ["two", 0.9, 1.3],
      ["threefour", 1.3, 3.0],
    ],
  );
});

test("changes alone go over the style a project has", async () => {
  const result = await captionVideo(client(), { source: video, look: "Boom" }, quiet);
  assert.ok(result.done);
  const style = await setStyle(client(), result.project_id, undefined, { font_size: 90 });
  assert.equal(style.font, findLook("Boom").config.font);
  assert.equal(style.font_size, 90);
});

test("subtitles are written next to the video", async () => {
  const result = await captionVideo(client(), { source: video }, quiet);
  assert.ok(result.done);
  const path = await exportSubtitles(client(), result.project_id, "srt", join(folder, "reel"));
  assert.equal(path, join(folder, "reel.srt"));
  assert.match(await readFile(path, "utf8"), /one two/);
});

test("a fix can mark a word to stand out, with or without new text, and set it back", async () => {
  const word = (text: string, start: number) => ({ text, start, end: start + 0.4, confidence: 1 });
  const transcript = {
    schema_version: 1,
    language: "en",
    language_detection: "manual",
    duration: 2,
    segments: [
      {
        id: "s",
        start: 0,
        end: 1.4,
        text: "one two three",
        words: [word("one", 0), word("two", 0.5), word("three", 1)],
      },
    ],
  } as Transcript;
  const marks = (t: Transcript) =>
    t.segments.flatMap((s) => s.words.map((w) => (w as { emphasis?: boolean }).emphasis ?? false));
  const marked = await applyFixes(transcript, [
    { index: 1, emphasis: true },
    { index: 2, text: "THREE", emphasis: true },
  ]);
  assert.deepEqual(marks(marked), [false, true, true]);
  assert.deepEqual(
    marked.segments[0]?.words.map((w) => w.text),
    ["one", "two", "THREE"],
  );
  const back = await applyFixes(marked, [{ index: 1, emphasis: false }]);
  assert.deepEqual(marks(back), [false, false, true]);
  assert.ok(!JSON.stringify(back.segments[0]?.words[1]).includes("emphasis"));
});

test("a vertical video starts with its captions above the apps' buttons, and a look keeps them there", () => {
  const first = LOOKS[0]?.config as StyleConfig;
  const start = startingStyle(first, 1080, 1920);
  assert.ok(start.position_y < first.position_y, "raised");
  assert.deepEqual(startingStyle(first, 1920, 1080), first, "a wide one as it is");
  const looked = styled(start, "Ripple");
  assert.equal(looked.animation, "ripple");
  assert.equal(looked.position_y, start.position_y, "the place belongs to the video");
  assert.equal(looked.font_size, start.font_size);
  assert.equal(styled(undefined, "Ripple").position_y, findLook("Ripple").config.position_y);
  // A look held by its left edge moves the block to that edge, as the editors do, and back.
  const card = styled(start, "Title Card");
  assert.equal(card.align, "left");
  assert.equal(card.position_x, 0.06);
  assert.equal(styled(card, "Ripple").position_x, 0.5);
});
