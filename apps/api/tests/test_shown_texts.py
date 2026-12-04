"""Texts the API sends for the web interface to show, translated there.

The note under each speech model in the list and under each export format is the API's English;
the web shows it with `t(note)`, so it is in the reader's language only if every
`apps/web/src/locales/*.json` has it (the web marks them in `src/lib/serverTexts.ts`). A changed
note fails here until the web has it in every language.
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from app.services.asr_models import ASR_MODELS
from app.services.render_formats import all_formats

_LOCALES = Path(__file__).resolve().parents[2] / "web" / "src" / "locales"

pytestmark = pytest.mark.skipif(
    not _LOCALES.is_dir(), reason="needs the web's sources (a full checkout)"
)


def _shown() -> set[str]:
    notes = {m.note for m in ASR_MODELS if m.note}
    return notes | {f.note for f in all_formats() if f.note}


@pytest.mark.parametrize("locale", sorted(p.stem for p in _LOCALES.glob("*.json")))
def test_every_note_the_interface_shows_is_translated(locale: str) -> None:
    table = json.loads((_LOCALES / f"{locale}.json").read_text())
    assert sorted(_shown() - table.keys()) == []
