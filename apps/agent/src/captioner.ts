/**
 * The actions the command line and the MCP server offer, on a server (`server.ts`) or on this
 * computer (`local/`). With neither OPENCAPTIONS_URL nor OPENCAPTIONS_KEY set, the work is done here;
 * otherwise on the server they name. A project is an id on a server and a file beside the video here.
 */
import type {
  CaptionRequest,
  Outcome,
  Progress,
  SaveOptions,
  Ticket,
  TranscriptView,
  WordFix,
} from "./captions.ts";
import { api, connectionFromEnv, type StyleConfig } from "./client.ts";
import type { Look } from "./looks.ts";
import type { SpeechModel } from "./models.ts";
import { serverCaptioner } from "./server.ts";

export interface Captioner {
  caption(request: CaptionRequest, progress: Progress, deadline?: number): Promise<Outcome>;
  resume(ticket: Ticket, progress: Progress, deadline?: number): Promise<Outcome>;
  setStyle(
    projectId: string,
    look: string | undefined,
    changes?: Partial<StyleConfig>,
  ): Promise<StyleConfig>;
  /** The presets the user saved, newest first: on the server with the account, else on this computer. */
  savedPresets(): Promise<Look[]>;
  /** Saves the project's style under `name`, for any later video. */
  savePreset(projectId: string, name: string): Promise<Look>;
  deletePreset(name: string): Promise<void>;
  readTranscript(projectId: string): Promise<TranscriptView>;
  fixWords(projectId: string, fixes: WordFix[]): Promise<number>;
  /** Every run of the words `find` replaced by `replacement` (none removes them); how many runs. */
  replaceWords(
    projectId: string,
    find: string,
    replacement: string,
    matchCase?: boolean,
  ): Promise<number>;
  save(
    projectId: string,
    options: SaveOptions,
    progress: Progress,
    deadline?: number,
  ): Promise<Outcome>;
  /** Next to the video unless `output` is given. Returns the path written. */
  exportSubtitles(
    projectId: string,
    kind: "srt" | "vtt" | "json",
    output?: string,
  ): Promise<string>;
  /** The speech models it can transcribe with, each with what was measured of it. */
  speechModels(): Promise<SpeechModel[]>;
}

/** Whether the environment names a server; without one, the work is done on this computer. */
export function wantsServer(env: NodeJS.ProcessEnv = process.env): boolean {
  return Boolean(env.OPENCAPTIONS_URL?.trim() || env.OPENCAPTIONS_KEY?.trim());
}

export async function captionerFromEnv(env: NodeJS.ProcessEnv = process.env): Promise<Captioner> {
  if (wantsServer(env)) return serverCaptioner(api(connectionFromEnv(env)));
  const { localCaptioner } = await import("./local/index.ts");
  return localCaptioner();
}
