"""The server's mapping of a model's pieces is held to the engine's cases.

`sherpa.words_from_tokens`, `sherpa.ends_sentence` and `sherpa.segments_from_words` mirror the
transcript crate's `tokens::words`, `text::ends_sentence` and `tokens::segments`
(apps/engine/transcript, which the phone and the agent run), and both read
apps/engine/testdata/token-words.json: a case added there must pass in both languages.
"""

from __future__ import annotations

import json
import math
from pathlib import Path
from typing import Any

import pytest

from app.models.schemas import Word
from app.transcription import phrases
from app.transcription.sherpa import (
    _separate,
    ends_sentence,
    segments_from_words,
    words_from_tokens,
)

_FIXTURE = json.loads(
    (Path(__file__).resolve().parents[2] / "engine" / "testdata" / "token-words.json").read_text()
)


@pytest.mark.parametrize("case", _FIXTURE["cases"], ids=lambda c: c["name"])
def test_tokens_make_the_words_the_shared_cases_say(case: dict[str, Any]) -> None:
    tokens = case["tokens"]
    made = words_from_tokens(
        [t["text"] for t in tokens],
        [t["start"] for t in tokens],
        [t["end"] - t["start"] for t in tokens],
        [math.log(t["confidence"]) for t in tokens],
    )
    words = [Word(text=text, start=s, end=e, confidence=c) for text, s, e, c in made]
    _separate(words)
    words = phrases.regroup(words)
    want = case["words"]
    assert [w.text for w in words] == [w["text"] for w in want]
    for got, expected in zip(words, want, strict=True):
        assert got.start == pytest.approx(expected["start"], abs=1e-4)
        assert got.end == pytest.approx(expected["end"], abs=1e-4)
        assert got.confidence == pytest.approx(expected["confidence"], abs=1e-4)


@pytest.mark.parametrize("case", _FIXTURE["sentence_ends"], ids=lambda c: c["text"])
def test_a_sentence_ends_where_the_shared_cases_say(case: dict[str, Any]) -> None:
    assert ends_sentence(case["text"]) is case["ends"]


@pytest.mark.parametrize("case", _FIXTURE["pause_segments"], ids=lambda c: c["name"])
def test_segments_end_where_the_shared_cases_say(case: dict[str, Any]) -> None:
    tokens = case["tokens"]
    made = words_from_tokens(
        [t["text"] for t in tokens],
        [t["start"] for t in tokens],
        [t["end"] - t["start"] for t in tokens],
        [math.log(t["confidence"]) for t in tokens],
    )
    words = [Word(text=text, start=s, end=e, confidence=c) for text, s, e, c in made]
    assert [seg.text for seg in segments_from_words(words)] == case["segments"]


_PHRASES = json.loads(
    (Path(__file__).resolve().parents[2] / "engine" / "testdata" / "phrases.json").read_text()
)


@pytest.mark.parametrize("case", _PHRASES, ids=lambda c: c["text"])
def test_text_is_cut_into_the_phrases_the_shared_cases_say(case: dict[str, Any]) -> None:
    text = case["text"]
    words = []
    for run in text.split():
        edges = [0, *phrases.cuts(run, text, case["language"]), len(run)]
        words += [run[a:b] for a, b in zip(edges, edges[1:], strict=False)]
    assert words == case["words"]
    if text != "今日は iPhone で撮影します。":  # a space the writer chose is not kept
        assert phrases.join(words) == text


_REGROUP = json.loads(
    (Path(__file__).resolve().parents[2] / "engine" / "testdata" / "regroup.json").read_text()
)


@pytest.mark.parametrize("case", _REGROUP, ids=lambda c: c["name"])
def test_words_become_the_phrases_the_shared_cases_say(case: dict[str, Any]) -> None:
    made = phrases.regroup([Word(**w) for w in case["words"]], case["language"])
    assert [w.text for w in made] == [w["text"] for w in case["phrases"]]
    for got, want in zip(made, case["phrases"], strict=True):
        assert got.start == pytest.approx(want["start"], abs=1e-4)
        assert got.end == pytest.approx(want["end"], abs=1e-4)
    again = phrases.regroup(made, case["language"])
    assert [w.text for w in again] == [w.text for w in made], "phrases stay as they are"
