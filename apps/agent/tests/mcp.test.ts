import assert from "node:assert/strict";
import { mkdtemp, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { api } from "../src/client.ts";
import { LOOKS } from "../src/looks.ts";
import { createServer } from "../src/mcp.ts";
import { serverCaptioner } from "../src/server.ts";
import { type Fake, KEY, startFake } from "./fake-server.ts";

process.env.OPENCAPTIONS_POLL_MS = "5";

let fake: Fake;
let client: Client;
let video: string;

before(async () => {
  fake = await startFake();
  const folder = await mkdtemp(join(tmpdir(), "opencaptions-mcp-"));
  video = join(folder, "clip.mp4");
  await writeFile(video, "frames");
  const [ours, theirs] = InMemoryTransport.createLinkedPair();
  await createServer(async () => serverCaptioner(api({ url: fake.url, key: KEY }))).connect(ours);
  client = new Client({ name: "test", version: "1" });
  await client.connect(theirs);
});
after(async () => {
  await client.close();
  await fake.close();
});

const text = (result: unknown) =>
  (result as { content: { text: string }[] }).content.map((c) => c.text).join("\n");

test("the tools are listed, each with a schema", async () => {
  const { tools } = await client.listTools();
  assert.deepEqual(tools.map((t) => t.name).sort(), [
    "caption_video",
    "check_progress",
    "delete_preset",
    "describe_style",
    "export_subtitles",
    "fix_words",
    "get_transcript",
    "list_looks",
    "replace_words",
    "save_preset",
    "save_video",
    "set_style",
    "speech_models",
  ]);
  const caption = tools.find((t) => t.name === "caption_video");
  assert.deepEqual(caption?.inputSchema.required, ["source"]);
  const style = caption?.inputSchema.properties?.style as { properties: object } | undefined;
  assert.ok(style && "font_size" in style.properties);
});

test("only the tools that change nothing say they are read-only", async () => {
  const { tools } = await client.listTools();
  const readOnly = tools.filter((t) => t.annotations?.readOnlyHint === true).map((t) => t.name);
  assert.deepEqual(readOnly.sort(), [
    "describe_style",
    "get_transcript",
    "list_looks",
    "speech_models",
  ]);
});

test("speech_models judges the server's models for a language, with the measurements", async () => {
  const result = await client.callTool({ name: "speech_models", arguments: { language: "ha" } });
  const text = (result.content as { text: string }[])[0]?.text ?? "";
  assert.match(text, /^For ha: omnilingual\./);
  // The server sent no facts for Large v3: the package's copy stands in.
  assert.match(text, /"error_rate": 98\.9/);
});

test("caption_video saves the video and reports progress", async () => {
  const progress: number[] = [];
  const result = await client.callTool(
    { name: "caption_video", arguments: { source: video, look: "Karaoke" } },
    undefined,
    { onprogress: (p) => progress.push(p.progress) },
  );
  assert.equal(result.isError, undefined);
  assert.match(text(result), /^Saved .*clip\.captioned\.mp4/);
  assert.ok(progress.length > 0);
});

test("a video's style is saved as a preset, used by name, and deleted", async () => {
  const captioned = await client.callTool({
    name: "caption_video",
    arguments: { source: video, look: "Karaoke", style: { text_color: "#123456" } },
  });
  const { project_id } = JSON.parse(text(captioned).slice(text(captioned).indexOf("{")));
  const use = (name: string, args: Record<string, unknown>) =>
    client.callTool({ name, arguments: args });

  assert.match(text(await use("save_preset", { project_id, name: "My podcast" })), /^Saved/);
  assert.match(text(await use("list_looks", {})), /Your saved presets:\nMy podcast:/);
  const again = await use("save_preset", { project_id, name: "my podcast" });
  assert.equal(again.isError, true);
  const set = await use("set_style", { project_id, look: "my podcast" });
  assert.match(text(set), /#123456/);
  assert.equal((await use("delete_preset", { name: "Karaoke" })).isError, true);
  assert.match(text(await use("delete_preset", { name: "My podcast" })), /^Deleted/);
  assert.doesNotMatch(text(await use("list_looks", {})), /Your saved presets/);
});

test("no word says rendering", async () => {
  const { tools } = await client.listTools();
  assert.doesNotMatch(JSON.stringify(tools), /render/i);
});

test("a failure comes back as the tool's error, in words", async () => {
  const result = await client.callTool({
    name: "get_transcript",
    arguments: { project_id: "nope" },
  });
  assert.equal(result.isError, true);
  assert.equal(text(result), "Project not found");
});

test("list_looks names every look", async () => {
  const result = await client.callTool({ name: "list_looks", arguments: {} });
  assert.equal(text(result).split("\n").length, LOOKS.length);
});
