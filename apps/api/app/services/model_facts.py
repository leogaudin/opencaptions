"""What was measured of each offered speech model, served with the models so a client (an agent above
all) can judge which one suits a language: error rates per language, speed, download size, strengths
and limits. The numbers live only in `speech_model_facts.json`, held to the benchmarks page by a test.
"""

from __future__ import annotations

import json
from functools import cache
from pathlib import Path

from app.core.config import Settings
from app.models.schemas import ModelFacts, ModelOption
from app.services.asr_models import all_models, recommended_for

_FILE = Path(__file__).with_name("speech_model_facts.json")


@cache
def _all() -> dict[str, ModelFacts]:
    models = json.loads(_FILE.read_text())["models"]
    return {model_id: ModelFacts(**facts) for model_id, facts in models.items()}


def facts_for(model_id: str) -> ModelFacts | None:
    """The measurements of a model; None for one that was not measured."""
    return _all().get(model_id)


def model_options(default_model: str) -> list[ModelOption]:
    """The offered models as the API serves them, with what they cover, what they are recommended for and
    what was measured of them."""
    built_in = Settings.model_fields["default_model"].default
    return [
        ModelOption(
            id=m.id,
            label=m.label,
            note=m.note,
            languages=m.language_codes,
            recommended_for=recommended_for(m, default_model, built_in),
            facts=facts_for(m.id),
        )
        for m in all_models()
    ]
