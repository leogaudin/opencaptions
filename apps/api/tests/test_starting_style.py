"""A new vertical video's captions start clear of the short-video apps' buttons."""

import json
import pathlib

from app.api.ingest import VERTICAL_CAPTION_Y, VERTICAL_MAX_RATIO, starting_style
from app.models.schemas import StyleConfig

_ZONES = pathlib.Path(__file__).resolve().parents[2] / "web" / "src" / "lib" / "safeZones.json"


def test_the_values_are_the_ones_the_apps_read() -> None:
    zones = json.loads(_ZONES.read_text(encoding="utf-8"))
    assert zones["max_ratio"] == VERTICAL_MAX_RATIO
    assert zones["caption_y"] == VERTICAL_CAPTION_Y
    bottom = next(z for z in zones["zones"] if z["name"] == "bottom")
    assert bottom["y"] > VERTICAL_CAPTION_Y, "the captions' middle is above the bottom zone"


def test_a_vertical_video_starts_with_its_captions_raised_and_the_rest_as_the_default() -> None:
    style = starting_style(1080, 1920)
    assert style is not None
    assert style["position_y"] == VERTICAL_CAPTION_Y
    assert {**style, "position_y": None} == {**StyleConfig().model_dump(), "position_y": None}


def test_any_other_video_keeps_the_default() -> None:
    assert starting_style(1920, 1080) is None
    assert starting_style(1080, 1080) is None
    assert starting_style(None, 1920) is None
