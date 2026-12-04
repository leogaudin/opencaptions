import { msg } from "./i18n";

/**
 * The notes the API sends with its speech models and export formats, which the interface shows
 * with `t(note)`: marked here so each has its translations (`apps/api/tests/test_shown_texts.py`
 * fails when the API sends one that is not). A note this list lacks shows in English.
 */
export const SERVER_TEXTS = [
  msg(
    "About 2.5x faster than Large v3 on a CPU, nearly as accurate; 25 European languages only; ~0.65 GB download.",
  ),
  msg("Less accurate, a smaller download (~480 MB); on a CPU, about as fast as Large v3."),
  msg("The most accurate, in about 100 languages; ~1.6 GB download."),
  msg(
    "For languages Whisper transcribes poorly, such as Hausa, Yoruba or Amharic: about 1,600 languages, in lowercase without punctuation; ~1 GB download.",
  ),
  msg("VP9 is slow to encode: expect 5 to 10 times the length of the video on a modern CPU."),
  msg("ProRes files are very large (~220 Mbps, roughly 1 GB per 40 seconds of video)."),
];
