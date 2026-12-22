"""A shared preset's link holds the style as a list of values, read by position, so the engine keeps
the fields and what each may hold in one file. It is the API's schema, in the order links use:
a new field goes at the end of both, or links already shared would be read wrong.
"""

from __future__ import annotations

import json
from pathlib import Path

from app.models.schemas import StyleConfig

FIELDS = Path(__file__).parents[2] / "engine" / "src" / "style_fields.json"


def test_the_engine_reads_links_with_the_schema_s_own_fields_and_limits() -> None:
    schema = StyleConfig.model_json_schema()["properties"]
    expected = [
        {"key": key} | {k: v for k, v in field.items() if k not in ("description", "title")}
        for key, field in schema.items()
    ]
    assert json.loads(FIELDS.read_text(encoding="utf-8")) == expected
