/**
 * Where a transcription runs: the provider (this server, OpenAI, another OpenCaptions server) with its
 * privacy notice. The same choice when a video is added and when it is transcribed again; the language and
 * the model come after it (`LanguageList`, `ModelChoice`). In hosted mode the operator
 * fixes the provider, so only the notice remains, if the audio leaves the machine.
 */
import { useT } from "@/lib/i18n";
import { inputClass } from "@/lib/ui";
import type { TranscriptionChoice } from "@/lib/useTranscriptionChoice";
import type { TranscriptionProvider } from "@/types";

export function TranscriptionEngine({ choice }: { choice: TranscriptionChoice }) {
  const t = useT();
  const { provider, remoteHost } = choice;
  return (
    <>
      {/* In hosted mode the provider is fixed by the operator, so there is nothing to choose. The
          privacy disclosure is kept regardless: if the audio leaves the machine the user is told,
          whoever decided that. */}
      {choice.hostedMode ? (
        provider !== "local" && <PrivacyDisclosure provider={provider} host={remoteHost} />
      ) : (
        <div>
          <label className="mb-1 block text-sm font-medium" htmlFor="provider">
            {t("Transcription provider")}
          </label>
          <select
            id="provider"
            value={provider}
            onChange={(e) => choice.setProvider(e.target.value as TranscriptionProvider)}
            className={inputClass}
          >
            <option value="local">{t("Local (faster-whisper, no upload)")}</option>
            <option value="openai" disabled={!choice.openaiConfigured}>
              OpenAI Whisper API
              {!choice.openaiConfigured && `, ${t("set OPENAI_API_KEY first")}`}
            </option>
            <option value="opencaptions" disabled={!choice.remoteConfigured}>
              {choice.remoteConfigured
                ? t("Another OpenCaptions server ({host})", { host: remoteHost })
                : t("Another OpenCaptions server, set TRANSCRIPTION_REMOTE_URL first")}
            </option>
          </select>
          {provider !== "local" && <PrivacyDisclosure provider={provider} host={remoteHost} />}
          {choice.defaultProvider !== provider && (
            <p className="mt-1 text-xs text-muted-foreground">
              Server default: {choice.defaultProvider}
            </p>
          )}
        </div>
      )}
    </>
  );
}

function PrivacyDisclosure({ provider, host }: { provider: TranscriptionProvider; host: string }) {
  const t = useT();
  if (provider === "opencaptions") {
    return (
      <div className="mt-2 rounded-md border border-amber-500/40 bg-amber-500/10 p-3 text-sm text-amber-300">
        <strong>{t("Privacy notice:")}</strong>{" "}
        {t(
          "your audio will be sent to {host}, which transcribes it and deletes the audio when it is done. This server keeps the result.",
          { host: host || t("the remote server") },
        )}
      </div>
    );
  }
  return (
    <div className="mt-2 rounded-md border border-amber-500/40 bg-amber-500/10 p-3 text-sm text-amber-300">
      <strong>{t("Privacy notice:")}</strong>{" "}
      {t("selecting the OpenAI provider will upload your audio to OpenAI's servers.")}{" "}
      <a
        href="https://openai.com/policies/api-data-usage-policies/"
        target="_blank"
        rel="noreferrer"
        className="underline"
      >
        {t("Their data usage policy applies.")}
      </a>{" "}
      {t("The local provider keeps everything on this machine.")}
    </div>
  );
}
