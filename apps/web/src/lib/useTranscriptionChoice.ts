/**
 * What a transcription is asked for, chosen the same way wherever one starts (a new project, a
 * re-transcription) and as the iPhone and Mac app choose it: where it runs, the spoken language, then a
 * model among those that cover it, one recommended. The engine makes the choice (`chooseTranscription`);
 * this keeps what was picked and remembered. Provider and model start at the deployment's own.
 */
import { useEffect, useState } from "react";
import { type Choice, chooseTranscription } from "@/lib/engine";
import { useTranscriptionSettings } from "@/lib/useTranscriptionSettings";
import type { TranscriptionProvider } from "@/types";

/** The host of a URL, or an empty string for none or a malformed one. */
function hostOf(url: string | null | undefined): string {
  if (!url) return "";
  try {
    return new URL(url).host;
  } catch {
    return "";
  }
}

/** The language last used and the model last used for each language, kept in this browser. */
const LANGUAGE_KEY = "transcribeLanguage";
const MODELS_KEY = "transcribeModels";

function stored(key: string): string | null {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function store(key: string, value: string): void {
  try {
    localStorage.setItem(key, value);
  } catch {
    // The choice just is not remembered (a private window).
  }
}

export function rememberedLanguage(): string | null {
  return stored(LANGUAGE_KEY);
}

export function rememberLanguage(language: string): void {
  store(LANGUAGE_KEY, language);
}

function rememberedModels(): Record<string, string> {
  try {
    return JSON.parse(stored(MODELS_KEY) ?? "{}") as Record<string, string>;
  } catch {
    return {};
  }
}

export function useTranscriptionChoice(initialLanguage: string | null) {
  const { settings, languages: supported, models, defaultModel } = useTranscriptionSettings();
  const defaultProvider = (settings?.transcription.provider ?? "local") as TranscriptionProvider;
  // Null until the user picks, so the choice tracks the deployment default and the recommendation.
  const [providerChoice, setProvider] = useState<TranscriptionProvider | null>(null);
  const [modelChoice, setModel] = useState<string | null>(null);
  const [languageChoice, setLanguage] = useState<string | null>(initialLanguage);
  const [choice, setChoice] = useState<Choice | null>(null);
  const provider = providerChoice ?? defaultProvider;
  const local = provider === "local" && models.length > 0;
  // Another provider (or a server that fixes the model) is one model that takes any language.
  const request = JSON.stringify({
    models: local ? models : [{ id: provider, recommended_for: null }],
    languages: supported.map((l) => l.code),
    language: languageChoice,
    preferred: navigator.languages ?? [],
    model: modelChoice,
    remembered: rememberedModels(),
  });
  useEffect(() => {
    let live = true;
    chooseTranscription(JSON.parse(request)).then(
      (c) => live && setChoice(c),
      (e) => console.error("the transcription choice failed", e),
    );
    return () => {
      live = false;
    };
  }, [request]);

  const labels = new Map(supported.map((l) => [l.code, l.label]));
  const language = choice?.language || languageChoice || "en";
  const model = local ? (choice?.model ?? defaultModel) : defaultModel;
  return {
    provider,
    model,
    language,
    languages: (choice?.languages ?? []).map((l) => ({
      ...l,
      label: labels.get(l.code) ?? l.code,
    })),
    /** The models that cover the language, in the server's order. */
    models: local ? models.filter((m) => choice?.models.includes(m.id)) : [],
    recommended: local ? (choice?.recommended ?? null) : null,
    defaultProvider,
    setProvider,
    setLanguage: (code: string) => {
      setLanguage(code);
      setModel(null);
    },
    /** A model picked by hand is remembered for this language. */
    setModel: (id: string) => {
      setModel(id);
      store(MODELS_KEY, JSON.stringify({ ...rememberedModels(), [language]: id }));
    },
    hostedMode: settings?.hosted_mode ?? false,
    openaiConfigured: settings?.transcription.openai_configured ?? false,
    remoteConfigured: settings?.transcription.remote_configured ?? false,
    remoteHost: hostOf(settings?.transcription.remote_url),
    /** Whether the provider or the model differs from the deployment's, so it has to be sent. */
    changedProvider: provider !== defaultProvider,
    changedModel: local && model !== defaultModel,
  };
}

export type TranscriptionChoice = ReturnType<typeof useTranscriptionChoice>;
