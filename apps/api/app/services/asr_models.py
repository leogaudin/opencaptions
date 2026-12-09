"""Every speech model the local provider can run, whichever engine runs it.

Whisper sizes are described in `whisper_models` (the offered ones are named below). Other models run on
sherpa-onnx (ONNX Runtime, CPU), each fetched from the Hugging Face repository named here on
first use. A model is added by describing it here; the provider seam above it does not change.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Literal

from app.services.whisper_models import WHISPER_MODELS

Engine = Literal["faster-whisper", "sherpa-onnx"]
# What a sherpa-onnx model is, which says how it is loaded and what its output holds.
Kind = Literal["nemo-transducer", "omnilingual-ctc"]


@dataclass(frozen=True, slots=True)
class AsrModelInfo:
    """A selectable local model."""

    id: str
    label: str
    note: str
    engine: Engine
    # ISO 639-1 codes the model transcribes; None when it takes any language Whisper does.
    languages: frozenset[str] | None = None
    # Hugging Face repository holding the files (engines other than faster-whisper).
    repo: str | None = None
    # The commit of that repository to fetch: a repository's latest files can change under us.
    revision: str | None = None
    # A sherpa-onnx model's architecture: a transducer gives each piece a duration and a probability,
    # a CTC model (Omnilingual) only a time, and writes no punctuation.
    kind: Kind | None = None
    # The languages it is the one to recommend for (docs/project/speech-model-benchmarks.md); None for any it
    # covers that no other model is named for (the model to fall back on); empty, never.
    recommended_for: frozenset[str] | None = frozenset()

    @property
    def language_codes(self) -> list[str] | None:
        """`languages` as a sorted list for the API; None when the model takes any language."""
        return None if self.languages is None else sorted(self.languages)


# Parakeet TDT v3 (NVIDIA) and Ultra (Moondream, trained from it): the 25 European languages.
_PARAKEET_LANGUAGES = frozenset(
    "bg hr cs da nl en et fi fr de el hu it lv lt mt pl pt ro ru sk sl es sv uk".split()  # noqa: SIM905
)

_SHERPA_MODELS: tuple[AsrModelInfo, ...] = (
    AsrModelInfo(
        id="parakeet-ultra",
        label="Parakeet Ultra",
        note=(
            "About 2.5x faster than Large v3 on a CPU, nearly as accurate; "
            "25 European languages only; ~0.65 GB download."
        ),
        engine="sherpa-onnx",
        languages=_PARAKEET_LANGUAGES,
        recommended_for=_PARAKEET_LANGUAGES,
        repo="leogaudin/sherpa-onnx-nemo-parakeet-ultra-int8",
        revision="f7bc472677ff70be95cdb0ef9df509fee6f5ec0b",
        kind="nemo-transducer",
    ),
    # Meta's Omnilingual ASR (CTC, 1,600+ languages, Apache 2.0), the 1B as k2-fsa exports it for
    # sherpa-onnx (int8). For the languages Whisper does badly: on Hausa it makes 23% errors against
    # Whisper's 99%, but on the languages Whisper does well about twice Whisper's (see
    # docs/project/speech-model-benchmarks.md). It needs no language, and writes lowercase with no
    # punctuation, so its segments end at pauses.
    AsrModelInfo(
        id="omnilingual",
        label="Omnilingual ASR",
        note=(
            "For languages Whisper transcribes poorly, such as Hausa, Yoruba or Amharic: about "
            "1,600 languages, in lowercase without punctuation; ~1 GB download."
        ),
        engine="sherpa-onnx",
        # The languages it was measured on, where Whisper makes two to five times its errors.
        recommended_for=frozenset("sw ha ta yo am".split()),  # noqa: SIM905
        repo="csukuangfj2/sherpa-onnx-omnilingual-asr-1600-languages-1B-ctc-v2-int8-2026-02-05",
        revision="5243e02858d1428b8fbeeb5f7f1cc6fccf4d9433",
        kind="omnilingual-ctc",
    ),
)

# What is offered: the iPhone app's list, so a person has the same choice on either, and Omnilingual,
# which the server and the npm package run and the app does not have yet. Other
# faster-whisper sizes still run (an API client may name one, and so may `DEFAULT_MODEL`); they
# are only not listed, because a longer ladder is noise to choose from.
_OFFERED_WHISPER = ("small", "large-v3-turbo")
_FALLBACK = "large-v3-turbo"

# Where the models other than Whisper sit in the list, which is in ascending size:
# after the Whisper size they are closest to.
_AFTER = {"parakeet-ultra": "small", "omnilingual": "large-v3-turbo"}


def _build() -> list[AsrModelInfo]:
    by_id = {m.id: m for m in WHISPER_MODELS}
    models = [
        AsrModelInfo(
            id=m.id,
            label=m.label,
            note=m.note,
            engine="faster-whisper",
            # Large v3 Turbo for every language no other model is named for.
            recommended_for=None if m.id == _FALLBACK else frozenset(),
        )
        for m in (by_id[i] for i in _OFFERED_WHISPER if i in by_id)
    ]
    for extra in _SHERPA_MODELS:
        anchor = next((i for i, m in enumerate(models) if m.id == _AFTER.get(extra.id)), None)
        models.insert(len(models) if anchor is None else anchor + 1, extra)
    return models


ASR_MODELS: list[AsrModelInfo] = _build()


def all_models() -> list[AsrModelInfo]:
    """All selectable local models, in ascending-size order."""
    return ASR_MODELS


def is_listed(model_id: str) -> bool:
    """Whether the local provider may be asked for this model: one of the offered models or a
    faster-whisper size. Anything else (a `repo/name`, a path) would be fetched or read by
    faster-whisper as the name of a Hugging Face repository or a directory."""
    return model_id in {m.id for m in ASR_MODELS} or model_id in {m.id for m in WHISPER_MODELS}


def find(model_id: str | None) -> AsrModelInfo | None:
    """The model with this id; None for an id nothing lists (faster-whisper may still take it)."""
    return next((m for m in ASR_MODELS if m.id == model_id), None)


def recommended_for(
    model: AsrModelInfo, default_model: str, built_in_default: str
) -> list[str] | None:
    """The languages to recommend `model` for, as served. An operator who sets another default model (Whisper,
    on a GPU) wants it wherever it can be used: it is then named for every language it covers (or falls back
    for all, if it takes any), and the others keep only the languages it does not cover."""
    chosen = find(default_model)
    if chosen is None or default_model == built_in_default:
        own = model.recommended_for
    elif model.id == chosen.id:
        own = chosen.languages
    elif chosen.languages is None or model.recommended_for is None:
        own = frozenset()
    else:
        own = model.recommended_for - chosen.languages
    return None if own is None else sorted(own)
