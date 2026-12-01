"""SherpaEngine: speech models other than Whisper, run with sherpa-onnx on the CPU.

The model sits behind `Recognizer`, which turns a window of audio into timed words. This
provider owns what every such model needs: fetching its files, cutting the audio into
windows (`chunking`), decoding them again when one comes back empty though it is not quiet,
and turning the words into a `Transcript`.
"""

from __future__ import annotations

import logging
import math
import os
from threading import Lock
from typing import Any

import numpy as np

from app.core.config import settings
from app.models.schemas import Transcript, TranscriptSegment, Word
from app.services import asr_models
from app.transcription.base import ProgressCallback, TranscriptionProvider
from app.transcription.chunking import SAMPLE_RATE, Words, decode_window, read_wav, windows
from app.transcription.fetch_progress import FetchPlan
from app.transcription.words import segment_of

logger = logging.getLogger(__name__)

# The longest window handed to a model. The models here are happy well beyond it; shorter
# windows keep an empty or garbled one cheap to decode again.
WINDOW_S = 20.0

# The transcript crate's rule for the end of a sentence (`text::ends_sentence`), held to the same cases in
# apps/engine/testdata/token-words.json: its marks, and what may close a quote after one.
_SENTENCE_END = (".", "!", "?", "…", "。", "！", "？", "؟", "।", "۔", "։", "።")
_CLOSERS = "\"')]”’»」』）"


def ends_sentence(text: str) -> bool:
    """Whether a word ends a sentence: "here.”" does, "U.S." does not (its dots are inside it)."""
    bare = text.rstrip(_CLOSERS)
    return bare.endswith(_SENTENCE_END) and "." not in bare.rstrip("".join(_SENTENCE_END))


def model_dir() -> str:
    """Where model files are cached; shared with faster-whisper."""
    return "/models"


def threads() -> int:
    """Threads for a decode: the setting, else every core this process may run on."""
    if settings.asr_threads > 0:
        return settings.asr_threads
    try:
        return len(os.sched_getaffinity(0))
    except AttributeError:  # not Linux
        return os.cpu_count() or 1


def words_from_tokens(
    tokens: list[str], starts: list[float], durations: list[float], log_probs: list[float]
) -> Words:
    """SentencePiece tokens grouped into timed words.

    A leading space (or the SentencePiece mark ▁) starts a word, and so does a piece of nothing but
    that mark: the piece after it begins the word. An empty piece and a special one (`<blank>`)
    are ignored. A word's confidence is the geometric mean of its pieces' probabilities. The
    transcript crate's `tokens::words` (apps/engine/transcript) is the same rule, and both are held to
    apps/engine/testdata/token-words.json.
    """
    words: list[list[Any]] = []  # [text, start, end, [log prob, ...]]
    boundary = True  # the next piece begins a word
    for index, token in enumerate(tokens):
        piece = token.replace("\u2581", " ")
        text = piece.strip()
        if not text or (text.startswith("<") and text.endswith(">")):
            boundary = boundary or piece.startswith(" ")
            continue
        start = float(starts[index])
        end = start + (float(durations[index]) if index < len(durations) else 0.0)
        log_prob = float(log_probs[index]) if index < len(log_probs) else 0.0
        if boundary or piece.startswith(" ") or not words:
            words.append([text, start, end, [log_prob]])
            boundary = False
        else:
            words[-1][0] += text
            words[-1][2] = end
            words[-1][3].append(log_prob)
    out: Words = []
    for text, start, end, probs in words:
        start = max(0.0, start)
        confidence = math.exp(sum(probs) / len(probs)) if probs else 1.0
        out.append((text, start, max(end, start), min(1.0, max(0.0, confidence))))
    return out


def segments_from_words(words: list[Word]) -> list[TranscriptSegment]:
    """Segments that end at a sentence's end; the rest of the words form the last one."""
    segments: list[TranscriptSegment] = []
    current: list[Word] = []
    for word in words:
        current.append(word)
        if ends_sentence(word.text):
            segments.append(segment_of(current))
            current = []
    if current:
        segments.append(segment_of(current))
    return segments


# What a model needs from its repository: the weights and the vocabulary.
_PATTERNS = ("*.onnx", "tokens.txt")


def _snapshot(model: asr_models.AsrModelInfo, *, local_only: bool) -> str:
    from huggingface_hub import snapshot_download

    assert model.repo is not None
    return snapshot_download(
        model.repo,
        revision=model.revision,
        cache_dir=model_dir(),
        local_files_only=local_only,
        allow_patterns=list(_PATTERNS),
    )


class SherpaEngine(TranscriptionProvider):
    """sherpa-onnx backed local transcription for the models `asr_models` lists for it."""

    name = "sherpa-onnx"

    def __init__(self) -> None:
        self._recognizer: Any | None = None
        self._model_id: str | None = None
        self._lock = Lock()

    def _info(self, model: str | None) -> asr_models.AsrModelInfo:
        info = asr_models.find(model)
        if info is None or info.engine != "sherpa-onnx":
            raise ValueError(f"{model!r} is not a sherpa-onnx model")
        return info

    def is_model_cached(self, model: str | None = None) -> bool:
        try:
            _snapshot(self._info(model), local_only=True)
        except Exception:  # noqa: BLE001, any failure to resolve locally means not cached
            return False
        return True

    def fetch_plan(self, model: str | None = None) -> FetchPlan | None:
        info = self._info(model)
        assert info.repo is not None
        return FetchPlan(info.repo, model_dir(), info.revision, _PATTERNS)

    def _load(self, model: str | None) -> Any:
        info = self._info(model)
        with self._lock:
            if self._recognizer is not None and self._model_id == info.id:
                return self._recognizer
            import sherpa_onnx

            folder = _snapshot(info, local_only=False)
            logger.info("Loading %s (sherpa-onnx, %d threads)", info.id, threads())
            self._recognizer = sherpa_onnx.OfflineRecognizer.from_transducer(
                encoder=f"{folder}/encoder.int8.onnx",
                decoder=f"{folder}/decoder.int8.onnx",
                joiner=f"{folder}/joiner.int8.onnx",
                tokens=f"{folder}/tokens.txt",
                model_type="nemo_transducer",
                num_threads=threads(),
            )
            self._model_id = info.id
            return self._recognizer

    def prepare(self, model: str | None = None) -> None:
        self._load(model)

    def _decode(self, recognizer: Any, window: np.ndarray) -> Words:
        stream = recognizer.create_stream()
        stream.accept_waveform(SAMPLE_RATE, window)
        recognizer.decode_stream(stream)
        result = stream.result
        return words_from_tokens(
            list(result.tokens),
            list(result.timestamps),
            list(result.durations),
            list(result.ys_log_probs),
        )

    def transcribe(
        self,
        audio_path: str,
        *,
        language: str = "auto",
        model: str | None = None,
        on_progress: ProgressCallback | None = None,
    ) -> Transcript:
        info = self._info(model)
        recognizer = self._load(model)
        samples = read_wav(audio_path)
        duration = len(samples) / SAMPLE_RATE

        all_words: list[Word] = []
        pieces = windows(samples, WINDOW_S)
        for start, end in pieces:
            found = decode_window(
                lambda w: self._decode(recognizer, w), samples[start:end], start / SAMPLE_RATE
            )
            all_words.extend(
                Word(text=text, start=s, end=min(e, duration), confidence=c)
                for text, s, e, c in found
            )
            if on_progress:
                on_progress(
                    min(1.0, end / len(samples)),
                    f"Transcribed {end / SAMPLE_RATE:.1f}s / {duration:.1f}s",
                )

        _separate(all_words)
        logger.info(
            "transcribed %.1fs of audio with %s: %d windows, %d words, last word at %.1fs",
            duration,
            info.id,
            len(pieces),
            len(all_words),
            all_words[-1].end if all_words else 0.0,
        )
        if on_progress:
            on_progress(1.0, "Transcription complete")
        return Transcript(
            schema_version=1,
            language=language if language not in {"auto", ""} else "en",
            language_detection="auto" if language in {"auto", ""} else "manual",
            duration=duration,
            segments=segments_from_words(all_words),
        )


def _separate(words: list[Word]) -> None:
    """Make every word end before the next one starts (windows can overlap by a token)."""
    for word, following in zip(words, words[1:], strict=False):
        if word.end > following.start:
            word.end = max(word.start, following.start)
