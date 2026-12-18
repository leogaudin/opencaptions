"""Saved looks: a user keeps their own caption styles, lists them newest first and deletes them."""

from __future__ import annotations

from typing import Any

from httpx import AsyncClient

from app.api import looks
from app.models.schemas import StyleConfig


def _style(**changes: Any) -> dict[str, Any]:
    return StyleConfig(**changes).model_dump(mode="json")


async def _save(c: AsyncClient, name: str, **changes: Any) -> Any:
    return await c.post("/api/v1/looks", json={"name": name, "config": _style(**changes)})


async def test_a_saved_look_is_listed_newest_first_with_its_style(
    first_client: AsyncClient,
) -> None:
    first = await _save(first_client, "Brand", font="Poppins", text_color="#FF0000")
    assert first.status_code == 201, first.text
    second = await _save(first_client, "  Podcast  ", font="Inter")
    assert second.json()["name"] == "Podcast"

    listed = (await first_client.get("/api/v1/looks")).json()
    assert [look["name"] for look in listed] == ["Podcast", "Brand"]
    assert listed[1]["config"]["font"] == "Poppins"
    assert listed[1]["config"]["text_color"] == "#FF0000"


async def test_a_look_needs_a_name_and_a_valid_style(first_client: AsyncClient) -> None:
    assert (await _save(first_client, "   ")).status_code == 422
    bad = await first_client.post(
        "/api/v1/looks", json={"name": "x", "config": {**_style(), "font_size": -4}}
    )
    assert bad.status_code == 422


async def test_a_deleted_look_is_gone(first_client: AsyncClient) -> None:
    look = (await _save(first_client, "Old")).json()
    assert (await first_client.delete(f"/api/v1/looks/{look['id']}")).status_code == 204
    assert (await first_client.get("/api/v1/looks")).json() == []
    again = await first_client.delete(f"/api/v1/looks/{look['id']}")
    assert again.status_code == 404
    assert again.json()["error"] == "look_not_found"


async def test_another_users_looks_are_neither_listed_nor_deletable(
    first_client: AsyncClient, user_b_client: AsyncClient
) -> None:
    look = (await _save(first_client, "Mine")).json()
    assert (await user_b_client.get("/api/v1/looks")).json() == []
    assert (await user_b_client.delete(f"/api/v1/looks/{look['id']}")).status_code == 404
    assert len((await first_client.get("/api/v1/looks")).json()) == 1


async def test_saving_stops_at_the_limit(first_client: AsyncClient, monkeypatch: Any) -> None:
    monkeypatch.setattr(looks, "MAX_LOOKS", 2)
    for name in ("a", "b"):
        assert (await _save(first_client, name)).status_code == 201
    over = await _save(first_client, "c")
    assert over.status_code == 409
    assert over.json()["error"] == "too_many_looks"
