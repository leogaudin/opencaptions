/**
 * The MCP server: the same actions as the command line, as tools an agent calls over stdio. A tool
 * that waits for the server reports progress, and stops waiting before clients give up on a call:
 * it hands back a ticket instead, and `check_progress` carries on from it.
 */
import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import {
  CallToolRequestSchema,
  ListToolsRequestSchema,
  type Tool,
} from "@modelcontextprotocol/sdk/types.js";
import { type Captioner, captionerFromEnv } from "./captioner.ts";
import type {
  CaptionRequest,
  Outcome,
  Progress,
  SaveOptions,
  Ticket,
  WordFix,
} from "./captions.ts";
import { OpenCaptionsError, type StyleConfig } from "./client.ts";
import { describeLooks, describeStyle, LOOKS, SAVE_SCHEMA, STYLE_SCHEMA } from "./looks.ts";
import { compare } from "./models.ts";
import { VERSION } from "./version.ts";

/** How long a tool waits for the server before handing back a ticket, in seconds. */
const WAIT_S = Number(process.env.OPENCAPTIONS_WAIT_SECONDS) || 45;

/**
 * The tools that change nothing say so, so a client such as Claude Desktop can let them run without
 * asking. The others write a video, a subtitle file or the project's words and style.
 */
const READ_ONLY = { readOnlyHint: true };

const save = SAVE_SCHEMA.properties;
const saveProperties = {
  format: { type: "string", description: "mp4 (the default), mp4-hevc, webm or mov (ProRes)" },
  resolution: { ...save.resolution, description: "The short side in pixels, or the source's" },
  frame_rate: { ...save.frame_rate, description: "Frames per second, or the source's" },
  captions_only: {
    type: "boolean",
    description:
      "The captions alone over solid green, with no sound, to key out in Remotion or a video editor",
  },
  transparent: {
    type: "boolean",
    description:
      "The captions alone over nothing, their transparency kept in the file (mov, as ProRes 4444, " +
      "the default then, or webm), with no sound: laid over anything in an editor with soft edges intact",
  },
  output: {
    type: "string",
    description: "Where to write the file. Default: next to the source, named <name>.captioned",
  },
};
const project = {
  type: "string",
  description: "The project id a caption_video call returned (on this computer, a file's path)",
};

const TOOLS: Tool[] = [
  {
    name: "caption_video",
    description:
      "Adds animated word-by-word captions to a video: transcribes the speech, styles it with a " +
      "look, and saves the captioned video next to the source. Returns its path and a project id " +
      "for follow-ups (get_transcript, fix_words, set_style, save_video). If it takes longer than " +
      "the call allows, it returns a ticket: pass it to check_progress.",
    inputSchema: {
      type: "object",
      properties: {
        source: {
          type: "string",
          description: "A video file path, or a direct http(s) link to one",
        },
        look: {
          type: "string",
          description: `A saved preset (list_looks) or a built-in look: ${LOOKS.map((l) => l.name).join(", ")}`,
        },
        style: {
          ...STYLE_SCHEMA,
          description: "Style settings over the look (describe_style lists every one)",
        },
        language: { type: "string", description: "ISO 639-1 code, or auto (the default)" },
        model: {
          type: "string",
          description:
            "A speech model id the server offers; its default if left out. Without a server, " +
            "parakeet-ultra (25 European languages), or omnilingual, which is used for any other " +
            "language given. speech_models compares them for a language",
        },
        transcript: {
          type: "string",
          description:
            "A file of captions to use instead of transcribing: SRT or WebVTT (its words timed " +
            "across each cue, in `language`), or the API's Transcript JSON",
        },
        ...saveProperties,
      },
      required: ["source"],
    },
  },
  {
    name: "check_progress",
    description: "Carries on with a caption_video or save_video that returned a ticket.",
    inputSchema: {
      type: "object",
      properties: { ticket: { type: "object", description: "The ticket, as it was returned" } },
      required: ["ticket"],
    },
  },
  {
    name: "speech_models",
    description:
      "The speech models that can transcribe here (on this computer, or on the OpenCaptions " +
      "server), judged for a language: the error rate measured in it, speed, download size, " +
      "strengths and limits, and the one suggested with why. Call it before caption_video when " +
      "the video is not in English, or when accuracy matters, and pass the suggested `model`.",
    inputSchema: {
      type: "object",
      properties: {
        language: {
          type: "string",
          description: "The video's language, an ISO 639-1 code (fr, ha, ja)",
        },
      },
      required: ["language"],
    },
    annotations: READ_ONLY,
  },
  {
    name: "list_looks",
    description:
      "The built-in caption looks and the user's saved presets, each with its animation, font and " +
      "colours.",
    inputSchema: { type: "object", properties: {} },
    annotations: READ_ONLY,
  },
  {
    name: "describe_style",
    description:
      "Every style setting with its type, range, default and meaning, for caption_video's and " +
      "set_style's `style`.",
    inputSchema: { type: "object", properties: {} },
    annotations: READ_ONLY,
  },
  {
    name: "get_transcript",
    description:
      "A project's captions as they show on the video, and every word with its index, to check " +
      "names and spelling before fix_words.",
    inputSchema: { type: "object", properties: { project_id: project }, required: ["project_id"] },
    annotations: READ_ONLY,
  },
  {
    name: "fix_words",
    description:
      "Sets words by the index get_transcript gave them, keeping their timing; empty text removes " +
      "a word, and count joins that many words into one spanning them all (two words heard for " +
      "one). emphasis: true makes a word stand out (set larger in every look), false sets it " +
      "back. Then save_video writes the video again.",
    inputSchema: {
      type: "object",
      properties: {
        project_id: project,
        fixes: {
          type: "array",
          items: {
            type: "object",
            properties: {
              index: { type: "integer", minimum: 0 },
              text: { type: "string" },
              count: {
                type: "integer",
                minimum: 1,
                description: "How many words from index the text replaces, as one word (default 1)",
              },
              emphasis: {
                type: "boolean",
                description:
                  "Make the word stand out (true) or set it back (false); text can be left out",
              },
            },
            required: ["index"],
          },
        },
      },
      required: ["project_id", "fixes"],
    },
  },
  {
    name: "replace_words",
    description:
      "Replaces a word or a run of words everywhere it is said, whatever its capitals and the " +
      "punctuation around it, each new word keeping the timing of the one it stands for: a name " +
      "heard wrong throughout, put right in one call. Empty text removes them (a filler word). " +
      "Then save_video writes the video again.",
    inputSchema: {
      type: "object",
      properties: {
        project_id: project,
        find: { type: "string", description: "The word or words as the captions have them" },
        text: { type: "string", description: "What they become; empty removes them" },
        match_case: {
          type: "boolean",
          description: "Only where the capitals match too (default: whatever the capitals)",
        },
      },
      required: ["project_id", "find", "text"],
    },
  },
  {
    name: "set_style",
    description:
      "Changes a project's style: a look, settings over it, or settings alone over the style it " +
      "has. Then save_video writes the video again.",
    inputSchema: {
      type: "object",
      properties: {
        project_id: project,
        look: { type: "string", description: "A built-in look or saved preset (list_looks)" },
        style: { ...STYLE_SCHEMA, description: "Style settings (describe_style)" },
      },
      required: ["project_id"],
    },
  },
  {
    name: "save_preset",
    description:
      "Saves a project's style as a preset under a name, to use as `look` on any later video.",
    inputSchema: {
      type: "object",
      properties: { project_id: project, name: { type: "string", maxLength: 60 } },
      required: ["project_id", "name"],
    },
  },
  {
    name: "delete_preset",
    description: "Deletes a saved preset. Only when the user asks; built-in looks stay.",
    inputSchema: {
      type: "object",
      properties: { name: { type: "string" } },
      required: ["name"],
    },
    annotations: { destructiveHint: true },
  },
  {
    name: "save_video",
    description:
      "Saves a project's captioned video again, after fix_words or set_style, or in another " +
      "format, size or as captions only.",
    inputSchema: {
      type: "object",
      properties: { project_id: project, ...saveProperties },
      required: ["project_id"],
    },
  },
  {
    name: "export_subtitles",
    description: "Writes a project's captions as SRT or VTT subtitles, or its transcript as JSON.",
    inputSchema: {
      type: "object",
      properties: {
        project_id: project,
        format: { type: "string", enum: ["srt", "vtt", "json"] },
        output: { type: "string", description: "Where to write it; next to the video by default" },
      },
      required: ["project_id", "format"],
    },
  },
];

type Args = Record<string, unknown>;

/** What a tool says back: the outcome in words, with the details as JSON for the next call. */
function said(text: string, details?: unknown) {
  const body = details === undefined ? text : `${text}\n${JSON.stringify(details, null, 2)}`;
  return { content: [{ type: "text" as const, text: body }] };
}

function outcome(result: Outcome) {
  return result.done
    ? said(`Saved ${result.output}`, { project_id: result.project_id, output: result.output })
    : said(`${result.message} Call check_progress with this ticket.`, { ticket: result.ticket });
}

function saveArgs(args: Args): SaveOptions {
  return {
    format: args.format as string | undefined,
    resolution: args.resolution as SaveOptions["resolution"],
    frame_rate: args.frame_rate as SaveOptions["frame_rate"],
    captions_only: args.captions_only as boolean | undefined,
    transparent: args.transparent as boolean | undefined,
    output: args.output as string | undefined,
  };
}

async function call(captioner: Captioner, name: string, args: Args, progress: Progress) {
  const deadline = Date.now() + WAIT_S * 1000;
  const id = args.project_id as string;
  switch (name) {
    case "caption_video":
      return outcome(
        await captioner.caption(
          { ...(args as unknown as CaptionRequest), ...saveArgs(args) },
          progress,
          deadline,
        ),
      );
    case "check_progress":
      return outcome(await captioner.resume(args.ticket as Ticket, progress, deadline));
    case "speech_models": {
      const language = String(args.language ?? "").toLowerCase();
      const result = compare(await captioner.speechModels(), language);
      return said(
        result.suggested
          ? `For ${language}: ${result.suggested}. ${result.why}`
          : `For ${language}: no suggestion. ${result.why}`,
        result,
      );
    }
    case "list_looks":
      return said(describeLooks(await captioner.savedPresets()));
    case "describe_style":
      return said(describeStyle());
    case "get_transcript":
      return said(
        "Captions as shown, then each word with its index:",
        await captioner.readTranscript(id),
      );
    case "fix_words":
      return said(
        `Fixed ${await captioner.fixWords(id, args.fixes as WordFix[])} words. Call save_video to write the video again.`,
      );
    case "replace_words": {
      const count = await captioner.replaceWords(
        id,
        args.find as string,
        args.text as string,
        args.match_case as boolean | undefined,
      );
      return said(
        count > 0
          ? `Replaced in ${count} places. Call save_video to write the video again.`
          : "Those words are not in the captions; get_transcript shows them as they are.",
      );
    }
    case "set_style": {
      const style = await captioner.setStyle(
        id,
        args.look as string | undefined,
        args.style as Partial<StyleConfig>,
      );
      return said("The style is set. Call save_video to write the video again.", style);
    }
    case "save_preset": {
      const preset = await captioner.savePreset(id, args.name as string);
      return said(`Saved the preset "${preset.name}". Use it as \`look\` on any video.`);
    }
    case "delete_preset":
      await captioner.deletePreset(args.name as string);
      return said(`Deleted the preset "${args.name}".`);
    case "save_video":
      return outcome(await captioner.save(id, saveArgs(args), progress, deadline));
    case "export_subtitles":
      return said(
        `Wrote ${await captioner.exportSubtitles(id, args.format as "srt" | "vtt" | "json", args.output as string | undefined)}`,
      );
    default:
      throw new OpenCaptionsError(`There is no tool called ${name}.`);
  }
}

export function createServer(connect: () => Promise<Captioner> = captionerFromEnv): Server {
  const server = new Server(
    { name: "opencaptions", version: VERSION },
    {
      capabilities: { tools: {} },
      instructions:
        "OpenCaptions adds animated word-by-word captions to videos, on this computer or on the " +
        "user's own OpenCaptions server. caption_video does it in one call; the other tools " +
        "adjust the result.",
    },
  );
  server.setRequestHandler(ListToolsRequestSchema, async () => ({ tools: TOOLS }));
  server.setRequestHandler(CallToolRequestSchema, async (request, extra) => {
    const token = request.params._meta?.progressToken;
    const progress: Progress = (fraction, message) => {
      if (token === undefined) return;
      void extra.sendNotification({
        method: "notifications/progress",
        params: { progressToken: token, progress: fraction, total: 1, message },
      });
    };
    try {
      return await call(
        await connect(),
        request.params.name,
        request.params.arguments ?? {},
        progress,
      );
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      return { ...said(message), isError: true };
    }
  });
  return server;
}

export async function serve(): Promise<void> {
  await createServer().connect(new StdioServerTransport());
}
