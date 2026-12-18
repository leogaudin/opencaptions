"""/api/v1/looks: the caller's saved looks, to list, save and delete.

A look is a name and a caption style. Applying one is the client's: it keeps where the caption is,
its size and how many words a line holds, as a built-in preset does. Keys may call these too, so
an agent can use the looks its user saved.
"""

from __future__ import annotations

from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Path, status
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import db_session, get_current_user
from app.api.errors import ApiError
from app.models import SavedLook, User
from app.models.schemas import SavedLookCreate, SavedLookRead

router = APIRouter(prefix="/looks", tags=["looks"])

# Enough for anyone's own collection, and a bound on what one account can store.
MAX_LOOKS = 100


@router.get("", response_model=list[SavedLookRead], summary="List saved looks")
async def list_looks(
    user: Annotated[User, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(db_session, scope="function")],
) -> list[SavedLook]:
    rows = await session.scalars(
        select(SavedLook)
        .where(SavedLook.user_id == user.id)
        .order_by(SavedLook.created_at.desc(), SavedLook.id)
    )
    return list(rows)


@router.post(
    "",
    response_model=SavedLookRead,
    status_code=status.HTTP_201_CREATED,
    responses={**ApiError.docs(ApiError.TOO_MANY_LOOKS)},
    summary="Save a look",
)
async def save_look(
    body: SavedLookCreate,
    user: Annotated[User, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(db_session, scope="function")],
) -> SavedLook:
    count = await session.scalar(
        select(func.count()).select_from(SavedLook).where(SavedLook.user_id == user.id)
    )
    if (count or 0) >= MAX_LOOKS:
        raise ApiError.TOO_MANY_LOOKS.exc()
    row = SavedLook(user_id=user.id, name=body.name, config=body.config.model_dump())
    session.add(row)
    await session.flush()
    return row


@router.delete(
    "/{look_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    responses={**ApiError.docs(ApiError.LOOK_NOT_FOUND)},
    summary="Delete a saved look",
)
async def delete_look(
    look_id: Annotated[UUID, Path()],
    user: Annotated[User, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(db_session, scope="function")],
) -> None:
    row = await session.get(SavedLook, look_id)
    # Another user's look is answered exactly like a missing one.
    if row is None or row.user_id != user.id:
        raise ApiError.LOOK_NOT_FOUND.exc()
    await session.delete(row)
