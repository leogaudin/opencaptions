/**
 * The captioner over an OpenCaptions server's API: open a video as a project, transcribe it, give it a
 * look, fix words, and save the captioned video or its subtitles. The server transcribes and draws;
 * a job that outlasts the wait leaves a ticket to carry on from.
 */
import { createWriteStream, openAsBlob } from "node:fs";
import { rename, rm, stat, writeFile } from "node:fs/promises";
import { basename, extname, resolve } from "node:path";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";
import type { ReadableStream as WebStream } from "node:stream/web";
import type { Captioner } from "./captioner.ts";
import {
  applyFixes,
  applyReplacement,
  backgroundOf,
  type CaptionRequest,
  captionsFromFile,
  type Destination,
  defaultOutput,
  formatOf,
  isUrl,
  type Outcome,
  type Progress,
  type SaveOptions,
  styled,
  type Ticket,
  type TranscriptView,
  viewTranscript,
  type WordFix,
} from "./captions.ts";
import {
  type Api,
  type Job,
  OpenCaptionsError,
  type RenderRequest,
  type StyleConfig,
  type Transcript,
  unwrap,
} from "./client.ts";
import { type Look, presetName, savedFor, savedPreset } from "./looks.ts";
import { factsFor, type SpeechModel } from "./models.ts";

/** How often a job is asked about, in milliseconds. */
const pollMs = () => Number(process.env.OPENCAPTIONS_POLL_MS) || 1000;

export async function openProject(client: Api, source: string): Promise<string> {
  if (isUrl(source)) {
    const title = basename(new URL(source).pathname) || "Video";
    return unwrap(
      await client.POST("/api/v1/projects", {
        body: { title, video_url: source },
        bodySerializer: (body) => form({ title: body.title, video_url: source }),
      }),
    ).id;
  }
  const path = resolve(source);
  const file = await stat(path).catch(() => undefined);
  if (!file?.isFile()) throw new OpenCaptionsError(`There is no video at ${path}.`);
  const video = await openAsBlob(path);
  return unwrap(
    await client.POST("/api/v1/projects", {
      body: { title: basename(path, extname(path)) },
      bodySerializer: (body) => form({ title: body.title }, ["video", video, basename(path)]),
    }),
  ).id;
}

function form(fields: Record<string, string>, file?: [string, Blob, string]): FormData {
  const data = new FormData();
  for (const [key, value] of Object.entries(fields)) data.append(key, value);
  if (file) data.append(...file);
  return data;
}

/** The models the server offers, each with what was measured of it (the package's copy if the
 * server is older than the measurements); none when the server fixes the model. */
export async function speechModels(client: Api): Promise<SpeechModel[]> {
  const capabilities = unwrap(await client.GET("/api/v1/transcription/capabilities"));
  return capabilities.models.map((m) => ({
    id: m.id,
    label: m.label,
    languages: m.languages ?? null,
    facts: m.facts ?? factsFor(m.id),
    runs: "on the OpenCaptions server" as const,
  }));
}

export async function getProject(client: Api, projectId: string) {
  return unwrap(
    await client.GET("/api/v1/projects/{project_id}", {
      params: { path: { project_id: projectId } },
    }),
  );
}

async function update(
  client: Api,
  projectId: string,
  body: { transcript?: Transcript; style_config?: StyleConfig },
) {
  return unwrap(
    await client.PATCH("/api/v1/projects/{project_id}", {
      params: { path: { project_id: projectId } },
      body,
    }),
  );
}

export async function startTranscription(
  client: Api,
  projectId: string,
  request: Pick<CaptionRequest, "language" | "model" | "provider">,
): Promise<Job> {
  return unwrap(
    await client.POST("/api/v1/projects/{project_id}/transcribe", {
      params: { path: { project_id: projectId } },
      body: {
        language: request.language ?? "auto",
        model: request.model ?? null,
        provider: request.provider ?? null,
      },
    }),
  );
}

/**
 * Waits for a job, reporting as it goes. True once it has finished; false when `deadline` (a time
 * in milliseconds) came first and it is still going. A job that failed or was cancelled throws.
 */
export async function waitForJob(
  client: Api,
  jobId: string,
  progress: Progress,
  deadline = Number.POSITIVE_INFINITY,
): Promise<boolean> {
  for (;;) {
    const job = unwrap(
      await client.GET("/api/v1/jobs/{job_id}", { params: { path: { job_id: jobId } } }),
    );
    if (job.status === "completed") return true;
    if (job.status === "failed") {
      throw new OpenCaptionsError(job.error ?? job.message ?? "The job failed on the server.");
    }
    if (job.status === "cancelled") throw new OpenCaptionsError("The job was cancelled.");
    progress(
      job.progress,
      job.message ?? (job.type === "transcription" ? "Transcribing" : "Saving"),
    );
    if (Date.now() + pollMs() > deadline) return false;
    await new Promise((done) => setTimeout(done, pollMs()));
  }
}

/**
 * The project's style set to a look, with changes over it; without a look the changes go over the
 * style it has.
 */
export async function setStyle(
  client: Api,
  projectId: string,
  look: string | undefined,
  changes: Partial<StyleConfig> = {},
): Promise<StyleConfig> {
  const project = await getProject(client, projectId);
  const saved = await savedFor(look, () => savedPresets(client));
  const style = styled(project.style_config, look, changes, saved);
  return (await update(client, projectId, { style_config: style })).style_config ?? style;
}

/** A server older than saved presets has none. */
export async function savedPresets(client: Api): Promise<Look[]> {
  const result = await client.GET("/api/v1/looks");
  return result.response.status === 404 ? [] : (unwrap(result) as Look[]);
}

export async function savePreset(client: Api, projectId: string, name: string): Promise<Look> {
  const project = await getProject(client, projectId);
  const body = {
    name: presetName(name, await savedPresets(client)),
    config: styled(project.style_config, undefined),
  };
  return unwrap(await client.POST("/api/v1/looks", { body })) as Look;
}

export async function deletePreset(client: Api, name: string): Promise<void> {
  const { id } = savedPreset(name, await savedPresets(client));
  unwrap(await client.DELETE("/api/v1/looks/{look_id}", { params: { path: { look_id: id } } }));
}

export async function readTranscript(client: Api, projectId: string): Promise<TranscriptView> {
  const project = await getProject(client, projectId);
  return viewTranscript(project.transcript, project.style_config, project.caption_offset_ms);
}

export async function fixWords(client: Api, projectId: string, fixes: WordFix[]): Promise<number> {
  const project = await getProject(client, projectId);
  await update(client, projectId, { transcript: await applyFixes(project.transcript, fixes) });
  return fixes.length;
}

export async function replaceWords(
  client: Api,
  projectId: string,
  find: string,
  replacement: string,
  matchCase = false,
): Promise<number> {
  const project = await getProject(client, projectId);
  const { transcript, count } = await applyReplacement(
    project.transcript,
    find,
    replacement,
    matchCase,
  );
  if (count > 0) await update(client, projectId, { transcript });
  return count;
}

function renderRequest(save: SaveOptions): RenderRequest & { green_screen: boolean } {
  const background = backgroundOf(save);
  return {
    format: formatOf(save),
    resolution: save.resolution ?? "original",
    frame_rate: save.frame_rate ?? "original",
    background,
    // How a server from before backgrounds (1.5 and older) is asked for green; a newer one ignores it.
    green_screen: background === "green",
  };
}

/** Whether the server saves `format` over nothing: one from before transparent backgrounds would
 * save the video in its place, so it is asked first. */
async function savesTransparent(client: Api, projectId: string, format: string): Promise<boolean> {
  const { video } = unwrap(
    await client.GET("/api/v1/projects/{project_id}/exports", {
      params: { path: { project_id: projectId } },
    }),
  );
  return video.some((f) => f.format === format && f.transparent === true);
}

/** Asks for the video; it comes back at once when an identical one was made before. */
export async function requestVideo(
  client: Api,
  projectId: string,
  save: SaveOptions,
): Promise<string | undefined> {
  if (
    backgroundOf(save) === "transparent" &&
    !(await savesTransparent(client, projectId, formatOf(save)))
  ) {
    throw new OpenCaptionsError(
      `This server cannot save the captions over nothing as ${formatOf(save)}: that needs MOV or WebM, ` +
        "on a server recent enough to offer it.",
    );
  }
  const answer = unwrap(
    await client.POST("/api/v1/projects/{project_id}/download", {
      params: { path: { project_id: projectId } },
      body: renderRequest(save),
    }),
  );
  return answer.ready ? undefined : (answer.job_id ?? undefined);
}

/** The file's query: its options, with the flag an older server reads green by. */
function downloadQuery(request: ReturnType<typeof renderRequest>) {
  const { resolution, frame_rate, background, green_screen } = request;
  return { resolution, frame_rate, background, green_screen };
}

/**
 * Writes the finished video to `output`, or to `stem` with the extension of the format the server
 * made. Returns the path written.
 */
export async function downloadVideo(
  client: Api,
  projectId: string,
  save: Destination,
): Promise<string> {
  const request = renderRequest(save);
  const { data, response } = await client.GET(
    "/api/v1/projects/{project_id}/download/{format_id}",
    {
      params: {
        path: { project_id: projectId, format_id: request.format },
        query: downloadQuery(request),
      },
      parseAs: "stream",
    },
  );
  if (!response.ok || !data) unwrap({ error: await response.json().catch(() => null), response });
  const named = /filename="[^"]*?(\.[a-z0-9]+)"/i.exec(
    response.headers.get("content-disposition") ?? "",
  );
  const output = save.output ?? `${save.stem}${named?.[1] ?? ".mp4"}`;
  const partial = `${output}.part`;
  try {
    await pipeline(Readable.fromWeb(data as WebStream<Uint8Array>), createWriteStream(partial));
    await rename(partial, output);
  } catch (error) {
    await rm(partial, { force: true });
    throw error;
  }
  return output;
}

/** Saves the captioned video, waiting for it up to `deadline`. */
export async function saveVideo(
  client: Api,
  projectId: string,
  save: Destination,
  progress: Progress,
  deadline?: number,
): Promise<Outcome> {
  const job = await requestVideo(client, projectId, save);
  if (job && !(await waitForJob(client, job, progress, deadline))) {
    return pending({ project_id: projectId, job_id: job, step: "save", save });
  }
  progress(1, "Writing the file");
  return {
    done: true,
    project_id: projectId,
    output: await downloadVideo(client, projectId, save),
  };
}

/** The captions as SRT or VTT, or the transcript as JSON, written next to `output`. */
export async function exportSubtitles(
  client: Api,
  projectId: string,
  kind: "srt" | "vtt" | "json",
  output: string,
): Promise<string> {
  const path = extname(output) === `.${kind}` ? output : `${output}.${kind}`;
  const options = { params: { path: { project_id: projectId } }, parseAs: "text" } as const;
  const { data, response } =
    kind === "srt"
      ? await client.GET("/api/v1/projects/{project_id}/export.srt", options)
      : kind === "vtt"
        ? await client.GET("/api/v1/projects/{project_id}/export.vtt", options)
        : await client.GET("/api/v1/projects/{project_id}/export.json", options);
  if (!response.ok || data === undefined) {
    unwrap({ error: await response.json().catch(() => null), response });
  }
  await writeFile(path, data ?? "");
  return path;
}

function pending(ticket: Ticket): Outcome {
  const what = ticket.step === "transcribe" ? "Transcribing" : "Saving the video";
  return { done: false, ticket, message: `${what} is still going on the server.` };
}

/** Opens, transcribes, styles and saves: the whole of "caption this video". */
export async function captionVideo(
  client: Api,
  request: CaptionRequest,
  progress: Progress,
  deadline?: number,
): Promise<Outcome> {
  progress(0, "Sending the video");
  const projectId = await openProject(client, request.source);
  const save = {
    ...request,
    stem: defaultOutput(request.source, backgroundOf(request) !== "video"),
  };
  if (request.look !== undefined || request.style !== undefined) {
    await setStyle(client, projectId, request.look, request.style);
  }
  if (request.transcript) {
    const { video_duration } = await getProject(client, projectId);
    const transcript = await captionsFromFile(
      request.transcript,
      video_duration ?? 0,
      request.language,
    );
    await update(client, projectId, { transcript });
  } else {
    const job = await startTranscription(client, projectId, request);
    if (!(await waitForJob(client, job.id, progress, deadline))) {
      return pending({
        project_id: projectId,
        job_id: job.id,
        step: "transcribe",
        save: saveOnly(save),
      });
    }
  }
  return saveVideo(client, projectId, saveOnly(save), progress, deadline);
}

export function saveOnly(save: Destination): Destination {
  const { format, resolution, frame_rate, captions_only, transparent, output, stem } = save;
  return { format, resolution, frame_rate, captions_only, transparent, output, stem };
}

/** Carries on from where a ticket was left. */
export async function resume(
  client: Api,
  ticket: Ticket,
  progress: Progress,
  deadline?: number,
): Promise<Outcome> {
  if (!(await waitForJob(client, ticket.job_id, progress, deadline))) return pending(ticket);
  if (ticket.step === "save") {
    progress(1, "Writing the file");
    const output = await downloadVideo(client, ticket.project_id, ticket.save);
    return { done: true, project_id: ticket.project_id, output };
  }
  return saveVideo(client, ticket.project_id, ticket.save, progress, deadline);
}

/** The captioner over `client`'s server. */
export function serverCaptioner(client: Api): Captioner {
  return {
    caption: (request, progress, deadline) => captionVideo(client, request, progress, deadline),
    resume: (ticket, progress, deadline) => resume(client, ticket, progress, deadline),
    setStyle: (id, look, changes) => setStyle(client, id, look, changes),
    savedPresets: () => savedPresets(client),
    savePreset: (id, name) => savePreset(client, id, name),
    deletePreset: (name) => deletePreset(client, name),
    readTranscript: (id) => readTranscript(client, id),
    fixWords: (id, fixes) => fixWords(client, id, fixes),
    replaceWords: (id, find, replacement, matchCase) =>
      replaceWords(client, id, find, replacement, matchCase),
    speechModels: () => speechModels(client),
    save: async (id, options, progress, deadline) => {
      const stem = defaultOutput(
        (await getProject(client, id)).title,
        backgroundOf(options) !== "video",
      );
      return saveVideo(client, id, { ...options, stem }, progress, deadline);
    },
    exportSubtitles: async (id, kind, output) =>
      exportSubtitles(
        client,
        id,
        kind,
        output ?? defaultOutput((await getProject(client, id)).title),
      ),
  };
}
