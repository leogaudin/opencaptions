"""The measured facts served with the models are the benchmarks page's numbers.

`speech_model_facts.json` is what clients (an agent choosing a model for a language above all) read;
docs/project/speech-model-benchmarks.md is where the measurements are written up. A number changed in
one and not the other fails here.
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from app.services import model_facts
from app.services.asr_models import all_models

_DOCS = Path(__file__).resolve().parents[3] / "docs" / "project" / "speech-model-benchmarks.md"

# The rows of the page's accuracy table that hold each model's numbers.
_ROWS = {
    "small": "Whisper small",
    "large-v3-turbo": "Whisper large-v3-turbo",
    "parakeet-ultra": "Parakeet Ultra (int8)",
    "omnilingual": "Omnilingual ASR 1B (int8)",
}
# The long-tail table's rows, and its columns' models.
_LONG_TAIL = {"Swahili": "sw", "Hausa": "ha", "Tamil": "ta", "Yoruba": "yo", "Amharic": "am"}
_LONG_TAIL_COLUMNS = ("large-v3-turbo", "omnilingual")


def _number(cell: str) -> float | None:
    found = re.match(r"\s*\**\s*([\d.]+)", cell)
    return float(found.group(1)) if found else None


def _page() -> dict[str, dict[str, float]]:
    """The page's error rates, by model and language."""
    lines = _DOCS.read_text().splitlines()
    header = next(line for line in lines if line.startswith("| Model | en |"))
    languages = [c.strip() for c in header.strip("|").split("|")][1:]
    rates: dict[str, dict[str, float]] = {model: {} for model in _ROWS}
    for line in lines:
        cells = line.strip().strip("|").split("|")
        name = cells[0].replace("*", "").strip()
        for model, row in _ROWS.items():
            if name.startswith(row) and len(cells) == len(languages) + 1:
                for language, cell in zip(languages, cells[1:], strict=True):
                    if (value := _number(cell)) is not None:
                        rates[model][language] = value
        if name in _LONG_TAIL and len(cells) == 3:
            for model, cell in zip(_LONG_TAIL_COLUMNS, cells[1:], strict=True):
                if (value := _number(cell)) is not None:
                    rates[model][_LONG_TAIL[name]] = value
    return rates


def test_every_offered_model_has_its_measurements() -> None:
    offered = {m.id for m in all_models()}
    assert {m for m in offered if model_facts.facts_for(m) is None} == set()
    assert model_facts.facts_for("not-a-model") is None


def test_a_model_is_measured_only_in_languages_it_takes() -> None:
    for model in all_models():
        facts = model_facts.facts_for(model.id)
        assert facts is not None
        if model.languages is not None:
            assert set(facts.error_rates) <= model.languages, model.id


@pytest.mark.skipif(not _DOCS.is_file(), reason="needs the docs (a full checkout)")
def test_the_error_rates_are_the_benchmarks_pages() -> None:
    page = _page()
    for model in _ROWS:
        facts = model_facts.facts_for(model)
        assert facts is not None
        assert facts.error_rates == page[model], model
