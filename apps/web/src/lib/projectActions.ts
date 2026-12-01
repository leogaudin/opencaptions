import * as api from "@/lib/api";
import { emptyTranscript, readSubtitles } from "@/lib/subtitles";
import { stripExt } from "@/lib/utils";
import type { Project, TranscriptionProvider } from "@/types";

/** A project that exists, and why its captions did not start (null: they did). */
export interface Started {
  project: Project;
  captionsError: string | null;
}

/** Transcription options for creating a project and starting its first job. */
export interface StartOptions {
  title?: string;
  provider?: TranscriptionProvider;
  model?: string;
  language?: string;
  /** A subtitle file to caption from instead of transcribing, its words in `language`. */
  subtitles?: File;
}

/** What a file upload reports and takes: progress, and a way to cancel. */
export type { UploadHooks } from "@/lib/api";

/**
 * The single "create a project from a local file, then start transcription"
 * path used by the /upload form. The caller navigates to the returned project.
 * Keeping project creation and transcription kickoff together prevents the file
 * and URL modes from drifting.
 *
 * Defaults mirror the upload form's out-of-the-box state: the privacy-first
 * local provider and auto language detection.
 */
export async function startProjectFromFile(
  file: File,
  opts: StartOptions = {},
  hooks: api.UploadHooks = {},
): Promise<Started> {
  const title = (opts.title ?? "").trim() || stripExt(file.name) || "Untitled";
  return withCaptions(await api.createProject(title, file, hooks), opts);
}

/** URL counterpart of {@link startProjectFromFile}, used by /upload URL mode. */
export async function startProjectFromUrl(
  videoUrl: string,
  opts: StartOptions = {},
): Promise<Started> {
  const title = (opts.title ?? "").trim() || "Untitled";
  return withCaptions(await api.createProjectFromUrl(title, videoUrl), opts);
}

/**
 * Start the first transcription, or caption from the subtitle file. The project exists whether or not this
 * works, so a failure is reported beside it: retrying the whole form would make a second copy of the video.
 */
async function withCaptions(project: Project, opts: StartOptions): Promise<Started> {
  const language = opts.language ?? "auto";
  try {
    if (opts.subtitles) {
      const base = emptyTranscript(language, project.video_duration ?? 0);
      const transcript = await readSubtitles(opts.subtitles, base);
      await api.updateProject(project.id, { transcript });
    } else {
      await api.startTranscription(project.id, {
        provider: opts.provider ?? "local",
        model: opts.model,
        language,
      });
    }
    return { project, captionsError: null };
  } catch (e) {
    return { project, captionsError: (e as Error).message };
  }
}
