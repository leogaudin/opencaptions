#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "faster-whisper>=1.2",
#   "sherpa-onnx>=1.13.8",
#   "sherpa-onnx-core>=1.13.8",
#   "huggingface-hub>=1.0",
#   "numpy>=2",
#   "pyarrow",
#   "soundfile",
# ]
# ///
"""How close a model's word times are to Whisper's, on the FLEURS clips of fleurs.py.

    uv run scripts/asr-bench/timing.py whisper en,fr,de,es,it 10     # the reference, kept in the cache
    uv run scripts/asr-bench/timing.py omnilingual-1b en,fr,de,es,it 10

Captions show each word as it is said, so a model is only usable if its words land where they are
spoken. Whisper large-v3-turbo's word times (faster-whisper, the server's) are the reference: they are
what the captions use today, not the truth, so read a difference under a tenth of a second as level.
The words of both readings are matched by their text, and for each matched word the gap between the
two start times is measured.

Each clip is read twice: as it is, and after 3 s of silence (`--pad`), where the reference is
Whisper's times moved by those 3 s. The second reading is the case of a caption after a pause: a model
that puts the first word after silence at the start of the window shows it there, seconds early. The
last figure needs no reference at all: how far the silence moved the model's own first word, against
the 3 s it should have (Whisper's own first word is often early, which the "first word" gap includes).
"""

from __future__ import annotations

import argparse
import difflib
import json
import statistics

import numpy as np
from fleurs import CACHE, LANGS, SHERPA, SR, clips, normalise

Words = list[tuple[str, float]]  # (word, start in seconds)


def reference(code: str, count: int) -> list[Words]:
    """Whisper's words and start times for each clip, computed once and kept in the cache."""
    path = CACHE / f"timing-whisper-{LANGS.get(code, code)}-{count}.json"
    if path.exists():
        return [[(w, t) for w, t in clip] for clip in json.loads(path.read_text())]
    from faster_whisper import WhisperModel

    model = WhisperModel("large-v3-turbo", device="cpu", compute_type="int8", cpu_threads=4)
    out = []
    for audio, _ in clips(code, count):
        segments, _ = model.transcribe(audio, language=code if code in LANGS else code.split("_")[0],
                                       vad_filter=False, beam_size=5, word_timestamps=True,
                                       condition_on_previous_text=False)
        out.append([(w.word, round(w.start, 3)) for s in segments for w in (s.words or [])])
    path.write_text(json.dumps(out, ensure_ascii=False))
    return out


def sherpa_words(engine: str, threads: int):
    """A function (audio, language, the clip's text) -> words with start times, for a sherpa-onnx CTC model
    of fleurs.py (which needs neither the language nor the text)."""
    import sherpa_onnx
    from huggingface_hub import snapshot_download

    folder = snapshot_download(SHERPA[engine][0], allow_patterns=["model.int8.onnx", "tokens.txt"])
    recognizer = sherpa_onnx.OfflineRecognizer.from_omnilingual_asr_ctc(
        model=f"{folder}/model.int8.onnx", tokens=f"{folder}/tokens.txt", num_threads=threads)

    def read(audio: np.ndarray, lang: str, text: str) -> Words:  # a CTC model needs neither lang nor text
        stream = recognizer.create_stream()
        stream.accept_waveform(SR, audio)
        recognizer.decode_stream(stream)
        return pieces_to_words(stream.result.tokens, stream.result.timestamps)

    return read


def pieces_to_words(tokens: list[str], times: list[float]) -> Words:
    """Characters (or word pieces) and their times into words: a word starts at its first piece."""
    words: Words = []
    current, start = "", 0.0
    for token, time in zip(tokens, times, strict=True):
        boundary = token in (" ", "|", "▁") or token.startswith("▁")
        piece = token.replace("▁", "").replace("|", "").strip()
        if boundary and current:
            words.append((current, start))
            current = ""
        if piece:
            if not current:
                start = time
            current += piece
    if current:
        words.append((current, start))
    return words


def gaps(expected: Words, got: Words, lang: str) -> tuple[list[float], int]:
    """For each word both readings share (matched by text), how far apart their starts are; and how
    many of the reference's words were matched."""
    a = [normalise(w, lang) for w, _ in expected]
    b = [normalise(w, lang) for w, _ in got]
    out = []
    for block in difflib.SequenceMatcher(a=a, b=b, autojunk=False).get_matching_blocks():
        for k in range(block.size):
            if a[block.a + k]:
                out.append(abs(expected[block.a + k][1] - got[block.b + k][1]))
    return out, len(out)


def first_gap(expected: Words, got: Words) -> float | None:
    """How far the first word lands from where it is said."""
    return abs(expected[0][1] - got[0][1]) if expected and got else None


def gap_sound(seconds: float, kind: str) -> np.ndarray:
    """What comes before the speech: silence, or a non-speech sound (noise under a held chord, about
    -25 dBFS), the closer case to a caption after music or shouting."""
    n = int(seconds * SR)
    if kind == "silence":
        return np.zeros(n, dtype="float32")
    t = np.arange(n) / SR
    chord = sum(np.sin(2 * np.pi * f * t) for f in (220.0, 277.2, 329.6)) / 3
    noise = np.random.default_rng(0).normal(0, 1, n)
    return (0.05 * chord + 0.03 * noise).astype("float32")


def report(name: str, read, wanted: list[str], count: int, pad: float, kind: str = "silence") -> None:
    """Prints, per language, the matched share and the median and 90th percentile start gaps, as read
    and after `pad` seconds of `kind` (gap_sound), with the first word's gap after it."""
    silence = gap_sound(pad, kind)
    for code in wanted:
        refs = reference(code, count)
        lang = code if code in LANGS else code.split("_")[0]
        plain, padded, firsts, moved, matched, total = [], [], [], [], 0, 0
        for (audio, text), ref in zip(clips(code, count), refs, strict=True):
            got = read(audio, lang, text)
            g, n = gaps(ref, got, lang)
            plain += g
            matched += n
            total += len(ref)
            shifted = [(w, t + pad) for w, t in ref]
            got_padded = read(np.concatenate([silence, audio]), lang, text)
            padded += gaps(shifted, got_padded, lang)[0]
            first = first_gap(shifted, got_padded)
            if first is not None:
                firsts.append(first)
            if got and got_padded:
                # Needs no reference: the silence should move the model's own first word by exactly `pad`.
                moved.append(abs(got_padded[0][1] - got[0][1] - pad))
        q = lambda xs, p: statistics.quantiles(xs, n=10)[p] if len(xs) > 9 else float("nan")
        print(f"{name:18s} {code:6s} matched {100 * matched / max(1, total):3.0f}%  "
              f"start gap median {statistics.median(plain or [0]):.2f}s p90 {q(plain, 8):.2f}s  |  "
              f"after {pad:.0f}s {kind}: median {statistics.median(padded or [0]):.2f}s p90 {q(padded, 8):.2f}s, "
              f"first word median {statistics.median(firsts or [0]):.2f}s max {max(firsts or [0]):.2f}s, "
              f"moved off by median {statistics.median(moved or [0]):.2f}s max {max(moved or [0]):.2f}s, "
              f"by over 0.5 s in {sum(m > 0.5 for m in moved)} of {len(moved)} clips", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("engine", help="whisper (the reference), or omnilingual-300m / omnilingual-1b")
    parser.add_argument("languages", nargs="?", default="en,fr,de,es,it")
    parser.add_argument("count", nargs="?", type=int, default=10)
    parser.add_argument("--pad", type=float, default=3.0, help="seconds of sound before each clip")
    parser.add_argument("--gap", choices=["silence", "noise"], default="silence", help="what those seconds hold")
    parser.add_argument("--threads", type=int, default=4)
    args = parser.parse_args()
    wanted = args.languages.split(",")
    if args.engine == "whisper":
        for code in wanted:
            print(code, sum(len(c) for c in reference(code, args.count)), "words", flush=True)
        return 0
    report(args.engine, sherpa_words(args.engine, args.threads), wanted, args.count, args.pad, args.gap)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
