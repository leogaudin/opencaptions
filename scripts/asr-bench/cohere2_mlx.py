#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "mlx-audio @ git+https://github.com/Blaizzy/mlx-audio.git@41fef3e98702bf59c75f2994a6227afdffefa62d",
#   "huggingface-hub>=1.0",
#   "numpy>=2",
#   "pyarrow",
#   "soundfile",
# ]
# ///
"""Cohere Transcribe 2 on an Apple-silicon Mac's GPU (MLX), on the clips and scoring of fleurs.py and timing.py.

    uv run scripts/asr-bench/cohere2_mlx.py accuracy mlx-community/cohere-transcribe-2.0-nano-8bit
    uv run scripts/asr-bench/cohere2_mlx.py accuracy mlx-community/cohere-transcribe-2.0-8bit en,fr,de 20
    uv run scripts/asr-bench/cohere2_mlx.py timing mlx-community/cohere-transcribe-2.0-nano-8bit en,fr,de,es,it 10

Transcribe 2 (2B) and its Nano (450M) know 14 languages, ten of them in fleurs.py's list (not ru, tr or
id), and time each word themselves with two heads on the encoder. `accuracy` gives the error rates and
the speed; `timing` gives the model's own word times against Whisper's, as timing.py does (run
`timing.py whisper` first for the reference). Unlike qwen3_mlx.py's aligner, the words timed are the
ones the model heard. mlx-audio's support is not in a release yet, so the script pins the commit that
merged it. The clip's language is given, as the server does once it has identified it, and the
transcript is verbatim, as captions show what is said.
"""

from __future__ import annotations

import argparse
import resource
import time

from fleurs import CHARACTER_SCORED, LANGS, SR, clips, edits, normalise
from timing import report

SUPPORTED = ("en", "fr", "de", "es", "it", "pt", "pl", "ja", "ko", "zh")


def main() -> int:
    import mlx.core as mx
    from mlx_audio.stt import load

    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mode", choices=["accuracy", "timing"])
    parser.add_argument("model", help="Transcribe 2 weights for MLX")
    parser.add_argument("languages", nargs="?", default="all")
    parser.add_argument("count", nargs="?", type=int, default=20)
    parser.add_argument("--gap", choices=["silence", "noise"], default="silence", help="timing: what precedes the speech")
    args = parser.parse_args()

    # MLX keeps freed GPU buffers for reuse; on an 8 GB Mac that cache is what runs out of memory.
    mx.set_cache_limit(0)
    wanted = [lang for lang in LANGS if lang in SUPPORTED] if args.languages == "all" else args.languages.split(",")
    name = args.model.split("/")[-1]

    started = time.time()
    model = load(args.model)
    load_seconds = time.time() - started

    def transcribe(audio, lang, timed):
        return model.generate(mx.array(audio), language=lang, transcript_mode="verbatim", word_timestamps=timed)

    if args.mode == "timing":

        def read(audio, lang, text):
            result = transcribe(audio, lang, True)
            return [(word["word"].strip(), float(word["start"])) for seg in result.segments for word in seg["words"]]

        report(name, read, wanted, args.count, 3.0, args.gap)
        return 0

    total_audio = total_decode = 0.0
    for lang in wanted:
        errors = units = 0
        for audio, reference in clips(lang, args.count):
            began = time.time()
            hypothesis = transcribe(audio, lang, False).text
            total_decode += time.time() - began
            total_audio += len(audio) / SR
            ref, hyp = normalise(reference, lang), normalise(hypothesis, lang)
            scored = (list(ref), list(hyp)) if lang in CHARACTER_SCORED else (ref.split(), hyp.split())
            errors += edits(*scored)
            units += len(scored[0])
        print(f"{name:22s} {lang}: {100.0 * errors / max(1, units):5.1f}% {'CER' if lang in CHARACTER_SCORED else 'WER'}",
              flush=True)
    rss = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // (1024 * 1024)
    print(f"{name:22s} load {load_seconds:.1f}s  {total_audio / max(total_decode, 1e-9):.1f}x real time  peak {rss} MB\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
