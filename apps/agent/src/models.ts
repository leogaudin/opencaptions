/**
 * The speech models that can transcribe here, and how each fares in a language: what was measured
 * of it (docs/project/speech-model-benchmarks.md, as the server serves it with its models, or the
 * package's copy for the ones on this computer), so an agent can judge for itself, and the one this
 * suggests, with why.
 */
import type { components } from "./generated/api.ts";
import measured from "./generated/speech_model_facts.json" with { type: "json" };

export type Facts = components["schemas"]["ModelFacts"];

export interface SpeechModel {
  id: string;
  label: string;
  /** ISO 639-1 codes it transcribes; null when it takes any language. */
  languages: string[] | null;
  facts: Facts | null;
  runs: "on this computer" | "on the OpenCaptions server";
}

/** A model judged for one language. */
export interface Assessment {
  id: string;
  label: string;
  runs: SpeechModel["runs"];
  /** Whether it transcribes the language at all. */
  takes_language: boolean;
  /** The word error rate measured in the language (character error rate in ja and zh), in percent. */
  error_rate: number | null;
  relative_speed: number | null;
  download_mb: number | null;
  strengths: string | null;
  limits: string | null;
}

export interface Comparison {
  language: string;
  suggested: string | null;
  why: string;
  models: Assessment[];
  about: string;
}

/** Under this gap in error rate two models are level: 20 clips a language cannot tell them apart. */
const LEVEL_WITHIN = 2;

/** The package's copy of the measurements, for a model the server did not describe. */
export function factsFor(id: string): Facts | null {
  return (measured.models as Record<string, Facts>)[id] ?? null;
}

const rateOf = (m: SpeechModel, language: string) => m.facts?.error_rates[language] ?? null;

function median(values: number[]): number {
  const sorted = [...values].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? (sorted[mid] ?? 0) : ((sorted[mid - 1] ?? 0) + (sorted[mid] ?? 0)) / 2;
}

/**
 * The models judged for a language: those measured in it first, by error rate; then those that take
 * it but were not measured in it; then those that do not take it. The suggestion is the most accurate
 * measured one, or a faster one within LEVEL_WITHIN points of it; with no measurement in the
 * language, the one with the lowest error rates across the languages measured.
 */
export function compare(models: SpeechModel[], language: string): Comparison {
  const takes = (m: SpeechModel) => m.languages === null || m.languages.includes(language);
  const speed = (m: SpeechModel) => m.facts?.relative_speed ?? 1;
  const inIt = models.filter((m) => takes(m) && rateOf(m, language) !== null);
  inIt.sort((a, b) => (rateOf(a, language) ?? 0) - (rateOf(b, language) ?? 0));
  const unmeasured = models.filter((m) => takes(m) && rateOf(m, language) === null);
  const refused = models.filter((m) => !takes(m));

  let suggested: SpeechModel | undefined;
  let why: string;
  const best = inIt[0];
  if (best) {
    const lowest = rateOf(best, language) ?? 0;
    const level = inIt.filter((m) => (rateOf(m, language) ?? 0) - lowest < LEVEL_WITHIN);
    suggested = level.reduce((a, b) => (speed(b) > speed(a) ? b : a), best);
    why =
      suggested === best
        ? `${best.label} has the lowest error rate measured in this language (${lowest}%).`
        : `${suggested.label} is within ${LEVEL_WITHIN} points of the lowest error rate measured ` +
          `in this language (${best.label}, ${lowest}%; ${suggested.label}, ` +
          `${rateOf(suggested, language)}%), which is level for 20 clips, at about ` +
          `${(speed(suggested) / speed(best)).toFixed(1)} times its speed.`;
  } else if (unmeasured.length > 0) {
    const overall = (m: SpeechModel) => median(Object.values(m.facts?.error_rates ?? { x: 100 }));
    const ranked = [...unmeasured].sort((a, b) => overall(a) - overall(b));
    suggested = ranked[0];
    const others = ranked.slice(1).map((m) => m.label);
    // Where the suggestion is known to do badly, from its own measurements.
    const poor = Object.entries(suggested?.facts?.error_rates ?? {})
      .filter(([, rate]) => rate >= 50)
      .map(([code, rate]) => `${code} ${rate}%`);
    why =
      `No model here was measured in this language. ${suggested?.label} has the lowest error rates ` +
      "across the languages that were" +
      (poor.length ? `, but does badly in some it takes (${poor.join(", ")})` : "") +
      "." +
      (others.length ? ` If its transcript is poor, try ${others.join(" or ")}.` : "");
  } else {
    why =
      models.length === 0
        ? "This server does not let a request choose the model."
        : "No model here transcribes this language; an OpenCaptions server with Whisper or " +
          "Omnilingual ASR may.";
  }

  const ordered = [...inIt, ...unmeasured, ...refused];
  if (suggested) ordered.unshift(...ordered.splice(ordered.indexOf(suggested), 1));
  return {
    language,
    suggested: suggested?.id ?? null,
    why,
    models: ordered.map((m) => ({
      id: m.id,
      label: m.label,
      runs: m.runs,
      takes_language: takes(m),
      error_rate: rateOf(m, language),
      relative_speed: m.facts?.relative_speed ?? null,
      download_mb: m.facts?.download_mb ?? null,
      strengths: m.facts?.strengths ?? null,
      limits: m.facts?.limits ?? null,
    })),
    about: measured.about,
  };
}
