"""Schema sanity tests."""

import pytest
from pydantic import ValidationError

from app.models.schemas import (
    ErrorResponse,
    StyleConfig,
    Transcript,
    TranscriptSegment,
    Word,
)


def test_word_validates_timestamps() -> None:
    w = Word(text="hello", start=0.0, end=0.5, confidence=0.99)
    assert w.text == "hello"


def test_a_word_marked_to_stand_out_keeps_the_mark_and_an_unmarked_one_has_no_field() -> None:
    marked = Word.model_validate({"text": "big", "start": 0.0, "end": 0.5, "emphasis": True})
    assert marked.model_dump()["emphasis"] is True
    plain = Word(text="small", start=0.0, end=0.5)
    # Unmarked transcripts are written exactly as before, so their render hash stays the same.
    assert "emphasis" not in plain.model_dump()
    cleared = Word.model_validate({"text": "x", "start": 0, "end": 1, "emphasis": False})
    assert "emphasis" not in cleared.model_dump()


def test_negative_timestamp_rejected() -> None:
    with pytest.raises(ValidationError):
        Word(text="x", start=-1.0, end=0.0)


def test_transcript_default_schema_version() -> None:
    t = Transcript(
        duration=5.0,
        segments=[
            TranscriptSegment(
                id="s1",
                words=[Word(text="hi", start=0.0, end=0.5)],
                start=0.0,
                end=0.5,
                text="hi",
            )
        ],
    )
    assert t.schema_version == 1
    assert t.language == "en"


def test_style_config_defaults() -> None:
    s = StyleConfig()
    assert s.font == "Poppins"
    assert s.position_x == 0.5
    assert s.position_y == 0.84
    assert s.animation == "highlight_slide"
    assert s.words_per_line == 3


def test_style_config_color_pattern_enforced() -> None:
    with pytest.raises(ValidationError):
        StyleConfig(text_color="not-a-color")


def test_style_config_shadow_supports_alpha() -> None:
    s = StyleConfig(shadow_color="#FF000080")
    assert s.shadow_color == "#FF000080"


def test_style_config_effects_default_to_off_and_are_bounded() -> None:
    s = StyleConfig()
    assert (s.shadow_offset_x, s.shadow_offset_y, s.glow_blur) == (0, 0, 0)
    assert (s.text_case, s.italic) == ("none", False)
    assert (s.fill_colors, s.extrude_shade) == ([], 0)
    assert s.extrude_back == "#00000000"
    assert (s.align, s.letter_spacing, s.stretch) == ("center", 0, 1)
    assert StyleConfig(shadow_offset_x=40, shadow_offset_y=-40).shadow_offset_x == 40
    for animation in (
        "word_sweep",
        "word_underline",
        "typewriter",
        "none",
        "word_bounce",
        "lyric_focus",
        "highlight_slide",
        "line_bar",
        "stickers",
        "word_press",
        "letter_rise",
        "word_slam",
        "drift",
        "blur_in",
    ):
        assert StyleConfig(animation=animation).animation == animation  # type: ignore[arg-type]
    for bad in (
        {"shadow_offset_x": 41},
        {"glow_blur": 41},
        {"extrude_shade": 1.1},
        {"align": "top"},
        {"layout": "grid"},
        {"letter_spacing": 1.1},
        {"letter_spacing": -0.3},
        {"stretch": 0.4},
        {"stretch": 2.1},
        {"fill_colors": ["#111111"] * 5},
        {"fill_colors": ["red"]},
        {"text_case": "lower"},
    ):
        with pytest.raises(ValidationError):
            StyleConfig(**bad)  # type: ignore[arg-type]


def test_style_config_reads_the_layout_of_styles_saved_before_align() -> None:
    assert StyleConfig(**{"layout": "stack"}).align == "justify"  # type: ignore[arg-type]
    assert StyleConfig(**{"layout": "line"}).align == "center"  # type: ignore[arg-type]
    assert StyleConfig(**{"layout": "stack", "align": "left"}).align == "left"  # type: ignore[arg-type]
    assert "layout" not in StyleConfig(**{"layout": "stack"}).model_dump()  # type: ignore[arg-type]
    assert StyleConfig(align="right", letter_spacing=-0.05, stretch=0.79).stretch == 0.79


def test_style_config_highlight_colours_are_one_to_four_hex_colours() -> None:
    assert StyleConfig().highlight_colors == ["#7C3AED"]
    four = ["#FFE600", "#22E06B", "#FF3B3B", "#00E5FF"]
    assert StyleConfig(highlight_colors=four).highlight_colors == four
    for bad in ([], ["#FFFFFF"] * 5, ["yellow"], ["#FFF"]):
        with pytest.raises(ValidationError):
            StyleConfig(highlight_colors=bad)


def test_error_response_shape() -> None:
    e = ErrorResponse(error="not_found", detail="missing", code=404)
    payload = e.model_dump()
    assert payload == {"error": "not_found", "detail": "missing", "code": 404, "field": None}


def test_word_looks_saved_before_they_were_removed_are_ignored() -> None:
    word = Word.model_validate({"text": "a", "start": 0, "end": 1, "variant": 4})
    assert "variant" not in word.model_dump()
    style = StyleConfig.model_validate({"variants": [{"scale": 0.5}]})
    assert "variants" not in style.model_dump()
