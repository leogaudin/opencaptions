#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "mlx-qwen3-asr[aligner]==0.4.4",
#   "huggingface-hub>=1.0",
#   "numpy>=2",
#   "pyarrow",
#   "soundfile",
# ]
# ///
"""Qwen3-ASR on an Apple-silicon Mac's GPU (MLX), on the clips and scoring of fleurs.py and timing.py.

    uv run scripts/asr-bench/qwen3_mlx.py accuracy mlx-community/Qwen3-ASR-1.7B-8bit           # 13 languages, 20 clips
    uv run scripts/asr-bench/qwen3_mlx.py accuracy mlx-community/Qwen3-ASR-1.7B-4bit en,fr,de 20
    uv run scripts/asr-bench/qwen3_mlx.py timing Qwen/Qwen3-ForcedAligner-0.6B en,fr,de,es,it 10

A Mac is where Qwen3-ASR could run for OpenCaptions: on a CPU its bf16 is fast only with AMX or
AVX512-BF16 (qwen3.py), while MLX runs it on the Mac's GPU, from mlx-qwen3-asr (a reimplementation of
the official model, Apache 2.0), with the weights quantised. `accuracy` gives the error rates and the
speed; `timing` gives the word times of Qwen3-ForcedAligner-0.6B (the model's own aligner, 11
languages) against Whisper's, as timing.py does (run `timing.py whisper` first for the reference). The
aligner is given each clip's own transcript, so the figures are the aligner's alone, whatever the
recogniser would have heard; and it is the only model loaded, which an 8 GB Mac needs. The clip's
language is given, as the server does once it has identified it.
"""

from __future__ import annotations

import argparse
import resource
import time

from fleurs import CHARACTER_SCORED, LANGS, SR, clips, edits, normalise
from timing import report


def main() -> int:
    from mlx_qwen3_asr import Session

    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mode", choices=["accuracy", "timing"])
    parser.add_argument("model", help="accuracy: Qwen3-ASR weights for MLX; timing: the forced aligner's")
    parser.add_argument("languages", nargs="?", default="all")
    parser.add_argument("count", nargs="?", type=int, default=20)
    parser.add_argument("--gap", choices=["silence", "noise"], default="silence", help="timing: what precedes the speech")
    args = parser.parse_args()
    import mlx.core as mx

    # MLX keeps freed GPU buffers for reuse; on an 8 GB Mac that cache is what runs out of memory.
    mx.set_cache_limit(0)
    wanted = list(LANGS) if args.languages == "all" else args.languages.split(",")

    name = args.model.split("/")[-1]
    if args.mode == "timing":
        from mlx_qwen3_asr import ForcedAligner
        from mlx_qwen3_asr.tokenizer import _LANGUAGE_CANONICAL

        aligner = ForcedAligner(args.model)

        def read(audio, lang, text):
            items = aligner.align(audio, text, _LANGUAGE_CANONICAL[lang])
            return [(item.text, float(item.start_time)) for item in items]

        report(name, read, wanted, args.count, 3.0, args.gap)
        return 0

    started = time.time()
    session = Session(model=args.model)

    load = time.time() - started
    total_audio = total_decode = 0.0
    for lang in wanted:
        errors = units = 0
        for audio, reference in clips(lang, args.count):
            began = time.time()
            hypothesis = session.transcribe(audio, language=lang).text
            total_decode += time.time() - began
            total_audio += len(audio) / SR
            ref, hyp = normalise(reference, lang), normalise(hypothesis, lang)
            scored = (list(ref), list(hyp)) if lang in CHARACTER_SCORED else (ref.split(), hyp.split())
            errors += edits(*scored)
            units += len(scored[0])
        print(f"{name:22s} {lang}: {100.0 * errors / max(1, units):5.1f}% {'CER' if lang in CHARACTER_SCORED else 'WER'}",
              flush=True)
    rss = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // (1024 * 1024)
    print(f"{name:22s} load {load:.1f}s  {total_audio / max(total_decode, 1e-9):.1f}x real time  peak {rss} MB\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
