#!/usr/bin/env node
/**
 * `opencaptions`: captions a video from the command line, or serves the same actions to an agent
 * over MCP (`opencaptions mcp`).
 */
import { parseArgs } from "node:util";
import { captionerFromEnv } from "./captioner.ts";
import type { CaptionRequest, Progress } from "./captions.ts";
import { OpenCaptionsError } from "./client.ts";
import { describeLooks, describeStyle } from "./looks.ts";
import { compare } from "./models.ts";
import { VERSION } from "./version.ts";

const HELP = `opencaptions ${VERSION}: animated captions for your videos.

  opencaptions caption <video or link> [options]   transcribe, style and save the captioned video
  opencaptions models <language>                    the speech models here, judged for a language
  opencaptions looks                                the built-in looks and your saved presets
  opencaptions looks save <name> <project>          save a captioned video's style as a preset
  opencaptions looks delete <name>                  delete a saved preset
  opencaptions style                                every style setting, for --style
  opencaptions mcp                                  serve these to an agent over MCP (stdio)

Options for caption:
  -o, --output <path>      where to write the video (default: <name>.captioned next to it)
  --look <name>            a built-in look or saved preset (default: Purple Punch)
  --style <json>           style settings over the look, e.g. '{"position_y":0.7}'
  --language <code>        ISO 639-1, or auto (default)
  --model <id>             a speech model the server offers (without one: parakeet-ultra, or
                           omnilingual for a language it does not cover)
  --transcript <file>      use these captions instead of transcribing: an SRT or WebVTT file, or
                           the API's Transcript JSON
  --format <id>            mp4 (default), mp4-hevc, webm or mov
  --resolution <side>      original (default), 2160, 1080 or 720
  --fps <rate>             original (default), 30 or 60
  --captions-only          the captions alone over green, no sound, to key out
  --transparent            the captions alone over nothing, kept in the file (MOV or WebM)
  --subtitles <kinds>      also write subtitles: srt, vtt, json, comma separated

It runs on this computer, with FFmpeg installed (OPENCAPTIONS_FFMPEG names its folder if it is not
on the PATH); the speech model (700 MB) is downloaded on first use. To use an OpenCaptions server instead, set OPENCAPTIONS_KEY (an API key from its Account
page) and OPENCAPTIONS_URL (default http://localhost:5173).`;

/** Progress on one line of the terminal, rewritten as it moves. */
const report: Progress = (fraction, message) => {
  if (process.stderr.isTTY) {
    process.stderr.write(`\r\x1b[2K${Math.round(fraction * 100)}% ${message}`);
  }
};

async function caption(args: string[]): Promise<void> {
  const { values, positionals } = parseArgs({
    args,
    allowPositionals: true,
    options: {
      output: { type: "string", short: "o" },
      look: { type: "string" },
      style: { type: "string" },
      language: { type: "string" },
      model: { type: "string" },
      transcript: { type: "string" },
      format: { type: "string" },
      resolution: { type: "string" },
      fps: { type: "string" },
      "captions-only": { type: "boolean" },
      transparent: { type: "boolean" },
      subtitles: { type: "string" },
    },
  });
  const source = positionals[0];
  if (!source) throw new OpenCaptionsError("Which video? opencaptions caption <video or link>");
  const request: CaptionRequest = {
    source,
    output: values.output,
    look: values.look,
    style: values.style ? JSON.parse(values.style) : undefined,
    language: values.language,
    model: values.model,
    transcript: values.transcript,
    format: values.format,
    resolution: values.resolution as CaptionRequest["resolution"],
    frame_rate: values.fps as CaptionRequest["frame_rate"],
    captions_only: values["captions-only"],
    transparent: values.transparent,
  };
  const captioner = await captionerFromEnv();
  const result = await captioner.caption(request, report);
  if (process.stderr.isTTY) process.stderr.write("\r\x1b[2K");
  if (!result.done) throw new OpenCaptionsError(result.message);
  console.log(result.output);
  for (const kind of (values.subtitles ?? "").split(",").filter(Boolean)) {
    if (kind !== "srt" && kind !== "vtt" && kind !== "json") {
      throw new OpenCaptionsError(`Subtitles are srt, vtt or json, not ${kind}.`);
    }
    console.log(
      await captioner.exportSubtitles(
        result.project_id,
        kind,
        result.output.replace(/\.[^.]+$/, ""),
      ),
    );
  }
}

/** The speech models here, judged for a language: the suggestion and why, then each one's numbers. */
async function models(language: string | undefined): Promise<void> {
  if (!language) throw new OpenCaptionsError("Name the video's language: opencaptions models fr");
  const result = compare(await (await captionerFromEnv()).speechModels(), language.toLowerCase());
  console.log(result.suggested ? `${result.suggested}: ${result.why}` : result.why);
  for (const m of result.models) {
    const rate = m.error_rate === null ? "not measured" : `${m.error_rate}% errors`;
    const facts = m.takes_language
      ? `${rate}, ${m.relative_speed ?? "?"}x speed`
      : "does not take it";
    console.log(`  ${m.id.padEnd(16)} ${facts}, ${m.runs}`);
  }
}

async function looks([action, name, project]: string[]): Promise<void> {
  const captioner = await captionerFromEnv();
  if (action === "save" && name && project) {
    console.log(`Saved the preset "${(await captioner.savePreset(project, name)).name}".`);
  } else if (action === "delete" && name) {
    await captioner.deletePreset(name);
    console.log(`Deleted the preset "${name}".`);
  } else if (action) {
    throw new OpenCaptionsError("opencaptions looks [save <name> <project> | delete <name>]");
  } else {
    console.log(describeLooks(await captioner.savedPresets()));
  }
}

/** A mistyped option, as `parseArgs` reports it: a usage problem, not a crash. */
function isUsageError(error: unknown): error is Error {
  const code = (error as { code?: unknown } | null)?.code;
  return error instanceof Error && typeof code === "string" && code.startsWith("ERR_PARSE_ARGS");
}

async function main(argv: string[]): Promise<void> {
  const [command, ...rest] = argv;
  if (rest.includes("--help") || rest.includes("-h")) {
    console.log(HELP);
    return;
  }
  switch (command) {
    case "caption":
      return caption(rest);
    case "models":
      return models(rest[0]);
    case "looks":
      return looks(rest);
    case "style":
      console.log(describeStyle());
      return;
    case "mcp": {
      const { serve } = await import("./mcp.ts");
      return serve();
    }
    case "--version":
    case "-v":
      console.log(VERSION);
      return;
    default:
      console.log(HELP);
      if (command && command !== "help" && command !== "--help" && command !== "-h") {
        process.exitCode = 2;
      }
  }
}

main(process.argv.slice(2)).catch((error: unknown) => {
  if (process.stderr.isTTY) process.stderr.write("\r\x1b[2K");
  if (isUsageError(error)) {
    console.error(`${error.message.split(". To specify")[0]}.\nSee opencaptions --help.`);
    process.exitCode = 2;
    return;
  }
  console.error(error instanceof OpenCaptionsError ? error.message : error);
  process.exitCode = 1;
});
