/** The sample caption a tile is drawn from. Plain data, so it is tested without the engine. */

/** The transcript a tile is drawn from, as far as it goes: the API's `Transcript` accepts it. */
export interface SampleTranscript {
  schema_version: number;
  language: string;
  language_detection: "manual";
  duration: number;
  segments: {
    id: string;
    words: {
      text: string;
      start: number;
      end: number;
      confidence: number;
    }[];
    start: number;
    end: number;
    text: string;
  }[];
}

export const WORDS = ["Make", "it", "pop"];
export const STEP = 0.4;

/** A sample caption: `words`, one after another. */
export function sample(words: readonly string[] = WORDS): SampleTranscript {
  const timed = words.map((text, i) => ({
    text,
    start: i * STEP,
    end: (i + 1) * STEP,
    confidence: 1,
  }));
  const end = words.length * STEP;
  return {
    schema_version: 1,
    language: "en",
    language_detection: "manual",
    duration: end,
    segments: [{ id: "sample", words: timed, start: 0, end, text: words.join(" ") }],
  };
}
