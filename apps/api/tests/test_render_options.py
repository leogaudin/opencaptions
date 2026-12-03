"""Download options: size and frame rate, resolved in one place for every caller."""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlparse
from uuid import UUID

import pytest
from httpx import AsyncClient

from app.models.schemas import RenderOptions
from app.services.render_formats import (
    available_frame_rates,
    available_resolutions,
    get_format,
    resolve_render_inputs,
)
from tests.conftest import _MINIMAL_TRANSCRIPT

_TRANSCRIPT = {"schema_version": 1, "language": "en", "duration": 1.0, "segments": []}


@dataclass
class _Project:
    video_width: int | None = 3840
    video_height: int | None = 2160
    video_fps: float | None = 59.94
    transcript: Any = None
    style_config: Any = None
    caption_offset_ms: Any = 0

    def __post_init__(self) -> None:
        self.transcript = self.transcript or _TRANSCRIPT


_SIZES = json.loads(
    (Path(__file__).resolve().parents[2] / "engine" / "testdata" / "output-sizes.json").read_text()
)


@pytest.mark.parametrize("case", _SIZES["cases"], ids=lambda c: c["name"])
def test_the_size_and_frame_rate_are_the_shared_cases(case: dict[str, Any]) -> None:
    width, height, fps = case["source"]
    options = RenderOptions(resolution=case["resolution"], frame_rate=case["frame_rate"])
    out = resolve_render_inputs(
        _Project(video_width=width, video_height=height, video_fps=fps), options
    )
    assert [out.width, out.height, out.fps] == case["expected"]


def test_the_choices_are_the_sources_own_and_the_others() -> None:
    assert available_frame_rates(_Project(video_fps=59.94)) == ["original", "30"]
    assert available_frame_rates(_Project(video_fps=29.97)) == ["original", "60"]
    assert available_frame_rates(_Project(video_fps=24)) == ["original", "30", "60"]
    assert available_resolutions(_Project()) == ["original", "1080", "720"]
    assert available_resolutions(_Project(video_width=640, video_height=360)) == [
        "original",
        "2160",
        "1080",
        "720",
    ]


def test_every_option_changes_the_hash() -> None:
    p = _Project()
    hashes = {
        resolve_render_inputs(p, RenderOptions.model_validate(kw)).hash_for("mp4")
        for kw in (
            {},
            {"resolution": "720"},
            {"frame_rate": "30"},
            {"background": "green"},
            {"background": "transparent"},
        )
    }
    assert len(hashes) == 5


def test_the_video_is_the_background_unless_another_is_asked_for() -> None:
    p = _Project()
    assert resolve_render_inputs(p).background == "video"
    assert resolve_render_inputs(p, RenderOptions(background="transparent")).background == (
        "transparent"
    )
    # Older clients ask for green with a flag of its own.
    legacy = RenderOptions.model_validate({"green_screen": True})
    assert legacy.background == "green"


def test_the_encoder_settings_are_part_of_the_hash(monkeypatch: pytest.MonkeyPatch) -> None:
    import dataclasses

    from app.services import render_formats

    inputs = resolve_render_inputs(_Project())
    before = inputs.hash_for("mp4")
    mp4 = get_format("mp4")
    assert mp4
    monkeypatch.setitem(render_formats.FORMATS, "mp4", dataclasses.replace(mp4, crf=mp4.crf + 1))  # type: ignore[operator]
    assert inputs.hash_for("mp4") != before, "a changed CRF makes a new file, not a stale one"


@pytest.mark.asyncio
async def test_a_download_is_requested_and_fetched_with_its_options(
    user_a: tuple[AsyncClient, UUID], seed_project: Any, monkeypatch: pytest.MonkeyPatch
) -> None:
    from app.storage import s3
    from app.tasks import render as render_task

    sent: list[tuple[Any, ...]] = []

    class _Result:
        id = "fake-task-id"

    def delay(*args: Any) -> _Result:
        sent.append(args)
        return _Result()

    stored: set[str] = set()
    monkeypatch.setattr(s3, "object_exists", lambda key: key in stored)
    monkeypatch.setattr(
        s3, "list_prefix", lambda prefix: [k for k in stored if k.startswith(prefix)]
    )

    # Which file each download looks for; none is streamed here.
    opened: list[str] = []

    def open_object(key: str, byte_range: str | None = None) -> dict[str, Any]:
        opened.append(key)
        raise s3.ObjectNotFoundError(key)

    monkeypatch.setattr(s3, "open_object", open_object)
    monkeypatch.setattr(render_task.render_video, "delay", delay)
    client, owner = user_a
    project_id = await seed_project(owner)  # no probed size: 1080 × 1920 at 30 fps
    base = f"/api/v1/projects/{project_id}"

    choices = (await client.get(f"{base}/exports")).json()["choices"]
    assert choices == {
        "resolutions": ["original", "2160", "720"],
        "frame_rates": ["original", "60"],
        "source_resolution": 1080,
        "source_fps": None,
    }

    options = {"resolution": "720", "frame_rate": "60"}
    r = await client.post(f"{base}/download", json={"format": "mp4", **options})
    assert r.status_code == 202, r.text
    full = {**options, "background": "video"}
    assert sent[0][2:] == ("mp4", full), "the worker gets the options"
    again = await client.post(f"{base}/download", json={"format": "mp4", **options})
    assert again.json()["job_id"] == r.json()["job_id"], "the same output is not queued twice"
    other = await client.post(f"{base}/download", json={"format": "mp4"})
    assert other.json()["job_id"] != r.json()["job_id"], "other options are another file"

    assert (await client.get(f"{base}/download/mp4", params=options)).status_code == 404
    stored.add(resolve_render_key(project_id, options))
    ready = (await client.post(f"{base}/download", json={"format": "mp4", **options})).json()
    assert ready["ready"] is True
    query = parse_qs(urlparse(ready["download_url"]).query)
    named = {k: v[0] for k, v in query.items()}
    assert named == {**options, "background": "video"}, "the link names the same file"
    bad = await client.post(f"{base}/download", json={"format": "mp4", "resolution": "999"})
    assert bad.status_code == 422
    clear = await client.post(
        f"{base}/download", json={"format": "mp4", "background": "transparent"}
    )
    assert clear.status_code == 400, "MP4 has no alpha channel"
    assert clear.json()["error"] == "format_not_transparent"
    queued = await client.post(
        f"{base}/download", json={"format": "mov", "background": "transparent"}
    )
    assert queued.status_code == 202, queued.text

    # An older client asks for green, and fetches it, with a flag of its own.
    await client.get(f"{base}/download/mp4", params={**options, "green_screen": "true"})
    assert opened[-1] == resolve_render_key(project_id, {**options, "background": "green"})


def resolve_render_key(project_id: UUID, options: dict[str, str]) -> str:
    """The key the seeded project's render with ``options`` is stored under."""
    seeded = _Project(
        video_width=None, video_height=None, video_fps=None, transcript=_MINIMAL_TRANSCRIPT
    )
    fmt = get_format("mp4")
    assert fmt
    return resolve_render_inputs(seeded, RenderOptions.model_validate(options)).object_key_for(
        str(project_id), fmt
    )
