#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "faster-whisper>=1.2",
#   "huggingface-hub>=1.0",
#   "numpy>=2",
#   "pyarrow",
#   "soundfile",
# ]
# ///
"""The phone's own speech models, as the app runs them, on the clips and scoring of fleurs.py and timing.py.

    uv run scripts/asr-bench/phone.py export DIR                       # the clips as WAV files, and what each says
    OC_BENCH_DIR=DIR OC_BENCH_MODEL=cohere-transcribe-2-nano swift test --filter PhoneBenchmark   # in apps/ios/OpenCaptionsKit
    uv run scripts/asr-bench/phone.py score DIR cohere-transcribe-2-nano

The app's models run through Core ML (WhisperKit, FluidAudio), which Python cannot drive, so the clips go
to the app's own `LocalTranscriber` as files: `export` writes each language's clips (and, for timing, the
first ones again after 3 s of silence), the Swift test `PhoneBenchmarkTests` transcribes them with the
model named and writes the words it got with their start times and how long each took, and `score` gives
the error rates, the speed, and the word times against Whisper's as timing.py does (run
`timing.py whisper` first for the reference). Measured on a Mac, this is the phone's code, not the
phone's speed: the Mac's Neural Engine is not an iPhone's.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from fleurs import CHARACTER_SCORED, LANGS, SR, clips, edits, normalise
from timing import gap_sound, report

PAD = 3.0
TIMED = ("en", "fr", "de", "es", "it")  # the languages timing.py has Whisper's word times for


def export(folder: Path, wanted: list[str], count: int, timed: int) -> None:
    import soundfile as sf

    (folder / "clips").mkdir(parents=True, exist_ok=True)
    manifest = []
    silence = gap_sound(PAD, "silence")
    for lang in wanted:
        for i, (audio, text) in enumerate(clips(lang, count)):
            for padded in (False, True) if lang in TIMED and i < timed else (False,):
                name = f"{lang}-{i:02d}{'-pad' if padded else ''}"
                sf.write(folder / "clips" / f"{name}.wav", np.concatenate([silence, audio]) if padded else audio, SR)
                manifest.append({"name": name, "lang": lang, "index": i, "padded": padded, "text": text,
                                 "seconds": len(audio) / SR + (PAD if padded else 0)})
    (folder / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=1))
    print(f"{len(manifest)} clips in {folder / 'clips'}")


def score(folder: Path, model: str, timed: int) -> None:
    manifest = json.loads((folder / "manifest.json").read_text())
    results = json.loads((folder / f"results-{model}.json").read_text())
    got = {(c["lang"], c["index"], c["padded"]): results[c["name"]] for c in manifest if c["name"] in results}
    # A language the model does not cover has no results, and nothing to score.
    langs = list(dict.fromkeys(c["lang"] for c in manifest if (c["lang"], c["index"], c["padded"]) in got))
    audio_s = decode_s = 0.0
    for lang in langs:
        errors = units = 0
        for c in (c for c in manifest if c["lang"] == lang and not c["padded"]):
            r = got.get((lang, c["index"], False))
            if r is None:
                continue
            audio_s += c["seconds"]
            decode_s += r["seconds"]
            hyp = " ".join(w["text"] for w in r["words"])
            ref, hyp = normalise(c["text"], lang), normalise(hyp, lang)
            scored = (list(ref), list(hyp)) if lang in CHARACTER_SCORED else (ref.split(), hyp.split())
            errors += edits(*scored)
            units += len(scored[0])
        kind = "CER" if lang in CHARACTER_SCORED else "WER"
        print(f"{model:24s} {lang}: {100.0 * errors / max(1, units):5.1f}% {kind}", flush=True)
    print(f"{model:24s} {audio_s / max(decode_s, 1e-9):.1f}x real time (the first clip includes loading)\n")

    # timing.report calls `read` on each clip, then on it after the silence: answer from the results, in that order.
    calls: dict[str, int] = {}

    def read(audio: np.ndarray, lang: str, text: str):
        n = calls.get(lang, 0)
        calls[lang] = n + 1
        return [(w["text"], w["start"]) for w in got[(lang, n // 2, n % 2 == 1)]["words"]]

    report(model, read, [lang for lang in TIMED if lang in langs], timed, PAD, "silence")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", choices=["export", "score"])
    parser.add_argument("folder", type=Path)
    parser.add_argument("model", nargs="?", help="score: the model id the Swift test ran")
    parser.add_argument("--languages", default="all")
    parser.add_argument("--count", type=int, default=20)
    parser.add_argument("--timed", type=int, default=10, help="clips per language also read after the silence")
    args = parser.parse_args()
    if args.action == "export":
        export(args.folder, list(LANGS) if args.languages == "all" else args.languages.split(","), args.count, args.timed)
    else:
        score(args.folder, args.model, args.timed)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
