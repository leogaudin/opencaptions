/** "Try your own video", above the demo's looks. Shown only where the browser can do it. */
import { Upload } from "lucide-react";
import { type ChangeEvent, useState } from "react";
import { getLanguage, LANGUAGES, useT } from "@/lib/i18n";
import type { ClipProject } from "./clips";
import {
  canTranscribe,
  LONGEST_MINUTES,
  OwnVideoError,
  type OwnVideoProblem,
  openOwnVideo,
  type Progress,
} from "./ownVideo";

/** The speech model writes Chinese one way, whichever script the page is in. */
const SPOKEN = LANGUAGES.filter((l) => l.code !== "zh-Hant");

export function OwnVideoButton({ onReady }: { onReady: (own: ClipProject) => void }) {
  const t = useT();
  const [language, setLanguage] = useState<string>(() => getLanguage().slice(0, 2));
  const [progress, setProgress] = useState<Progress | "reading" | null>(null);
  const [problem, setProblem] = useState<OwnVideoProblem | null>(null);
  if (!canTranscribe()) return null;

  const open = async (event: ChangeEvent<HTMLInputElement>): Promise<void> => {
    const file = event.target.files?.[0];
    event.target.value = ""; // the same file can be picked again
    if (!file) return;
    setProblem(null);
    setProgress("reading");
    try {
      onReady(await openOwnVideo(file, language, setProgress));
    } catch (error) {
      setProblem(error instanceof OwnVideoError ? error.problem : "failed");
    }
    setProgress(null);
  };

  const status = (): string => {
    if (problem === "unreadable") return t("This browser cannot read this video.");
    if (problem === "too-long")
      return t("Choose a video of up to {n} minutes.", { n: LONGEST_MINUTES });
    if (problem === "no-words") return t("No speech was found in this video.");
    if (problem) return t("This video could not be transcribed.");
    if (progress === null)
      return t("Your video is not uploaded. The first time, a 200 MB speech model is downloaded.");
    if (progress !== "reading" && progress.step === "downloading")
      return t("Downloading the speech model: {n}%", { n: Math.round(progress.percent) });
    return t("Transcribing…");
  };

  return (
    <div className="mb-4 border-b border-border pb-4" data-testid="own-video">
      <div className="flex flex-wrap items-center gap-2">
        <label
          className={`inline-flex cursor-pointer items-center gap-2 rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground focus-within:ring-2 focus-within:ring-ring focus-within:ring-offset-2 ${
            progress ? "pointer-events-none opacity-60" : ""
          }`}
        >
          <Upload className="h-4 w-4" aria-hidden />
          {t("Try your own video")}
          <input
            type="file"
            accept="video/*"
            className="sr-only"
            disabled={progress !== null}
            onChange={open}
          />
        </label>
        <select
          aria-label={t("Spoken language")}
          value={language}
          disabled={progress !== null}
          onChange={(e) => setLanguage(e.target.value)}
          className="rounded-md border border-border bg-card px-2 py-2 text-sm"
        >
          {SPOKEN.map((l) => (
            <option key={l.code} value={l.code}>
              {l.name}
            </option>
          ))}
        </select>
      </div>
      <p className="mt-2 text-xs text-muted-foreground" role="status">
        {status()}
      </p>
    </div>
  );
}
