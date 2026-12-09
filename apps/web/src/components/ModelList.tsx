import { Check } from "lucide-react";
import { useT } from "@/lib/i18n";
import type { TranscriptionChoice } from "@/lib/useTranscriptionChoice";
import type { ModelOption } from "@/types";

/**
 * The speech models that cover the spoken language, a row each with its note, the recommended one marked:
 * what the iPhone and Mac app show after the language.
 */
export function ModelList({
  models,
  value,
  onChange,
  recommended,
  testId,
}: {
  models: ModelOption[];
  value: string;
  onChange: (id: string) => void;
  recommended: string | null;
  testId?: string;
}) {
  const t = useT();
  if (models.length === 0) return null;
  return (
    <div
      role="radiogroup"
      aria-label={t("Speech model")}
      data-testid={testId}
      className="space-y-2"
    >
      {models.map((model) => {
        const selected = model.id === value;
        return (
          <label
            key={model.id}
            data-testid={`model-${model.id}`}
            className={`flex w-full cursor-pointer items-center gap-3 rounded-xl border px-4 py-3 text-start transition-colors has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-primary ${
              selected ? "border-primary bg-primary/10" : "border-border bg-card hover:bg-accent/50"
            }`}
          >
            <input
              type="radio"
              name="speech-model"
              value={model.id}
              checked={selected}
              onChange={() => onChange(model.id)}
              className="sr-only"
            />
            <span className="min-w-0 flex-1">
              <span className="flex items-center gap-2 text-sm font-semibold">
                {model.label}
                {model.id === recommended && (
                  <span
                    data-testid="recommended"
                    className="rounded-full bg-primary/15 px-2 py-0.5 text-[10px] font-semibold text-primary"
                  >
                    {t("Recommended")}
                  </span>
                )}
              </span>
              {model.note && (
                <span className="mt-0.5 block text-xs text-muted-foreground">{t(model.note)}</span>
              )}
            </span>
            {selected && <Check className="h-4 w-4 shrink-0 text-primary" aria-hidden />}
          </label>
        );
      })}
    </div>
  );
}

/** The model step of a transcription, after the language: shown only when this server runs the models. */
export function ModelChoice({ choice }: { choice: TranscriptionChoice }) {
  const t = useT();
  if (choice.models.length === 0) return null;
  return (
    <div>
      <div className="mb-2 text-sm font-medium">{t("Speech model")}</div>
      <ModelList
        models={choice.models}
        value={choice.model}
        onChange={choice.setModel}
        recommended={choice.recommended}
        testId="model-list"
      />
    </div>
  );
}
