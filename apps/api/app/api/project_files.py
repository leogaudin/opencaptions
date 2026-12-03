"""/api/v1/projects/{id}: requesting and fetching the finished video, the source and poster, and the exports."""

from __future__ import annotations

import asyncio
import json
import logging
from collections.abc import Iterator
from typing import Annotated
from urllib.parse import urlencode

from fastapi import APIRouter, Depends, Path, Query, Request, status
from fastapi.responses import JSONResponse, PlainTextResponse, Response, StreamingResponse
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    db_session,
    get_current_user,
    get_owned_project,
    get_owned_project_light,
)
from app.api.errors import ApiError
from app.models import ACTIVE_JOB_STATUSES, Job, Project, User
from app.models.schemas import (
    DownloadResponse,
    ErrorResponse,
    ExportChoices,
    ExportsResponse,
    RenderOptions,
    RenderRequest,
    SubtitleExportLinks,
    Transcript,
    VideoExportOption,
)
from app.services import subtitles
from app.services.entitlements import KIND_RENDER, resolve_policy
from app.services.render_formats import (
    all_formats,
    available_frame_rates,
    available_resolutions,
    get_format,
    render_object_key,
    renders_prefix,
    resolve_render_inputs,
    source_short_side,
)
from app.storage import s3

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/projects", tags=["projects"])


@router.post(
    "/{project_id}/download",
    response_model=DownloadResponse,
    status_code=status.HTTP_200_OK,
    responses={
        202: {
            "model": DownloadResponse,
            "description": "Render job queued, `ready` is false, `job_id` is populated",
        },
        **ApiError.docs(
            ApiError.PROJECT_NOT_FOUND,
            ApiError.UNKNOWN_FORMAT,
            ApiError.FORMAT_NOT_TRANSPARENT,
            ApiError.NO_VIDEO,
            ApiError.NO_TRANSCRIPT,
        ),
    },
    summary="Request video download",
)
async def request_download(
    proj: Annotated[Project, Depends(get_owned_project)],
    body: RenderRequest,
    session: Annotated[AsyncSession, Depends(db_session, scope="function")],
    user: Annotated[User, Depends(get_current_user)],
) -> DownloadResponse | Response:
    """Request a rendered video in a given format.

    Content-addressed: an existing object returns 200 with a URL, otherwise a job
    is enqueued and 202 returned. Concurrent requests for the same hash dedup
    onto the in-flight job.
    """
    project_id = proj.id

    # Validate format
    fmt = get_format(body.format)
    if fmt is None:
        raise ApiError.UNKNOWN_FORMAT.exc(
            f"Unknown format '{body.format}'. Valid formats: {[f.id for f in all_formats()]}"
        )

    # Must have a video
    if not proj.video_storage_key:
        raise ApiError.NO_VIDEO.exc()

    # Must have a transcript
    if proj.transcript is None:
        raise ApiError.NO_TRANSCRIPT.exc("Cannot render: project has no transcript yet")

    # Compute the content-addressed hash for this render configuration
    options = RenderOptions.model_validate(body.model_dump(exclude={"format"}))
    if options.background == "transparent" and not fmt.transparent:
        raise ApiError.FORMAT_NOT_TRANSPARENT.exc()
    inputs = resolve_render_inputs(proj, options)
    render_hash = inputs.hash_for(fmt.id)

    output_key = render_object_key(str(project_id), fmt.id, render_hash, fmt.extension)

    # Cache HIT: the content-addressed object already exists in storage.
    exists = await asyncio.to_thread(s3.object_exists, output_key)
    if exists:
        return DownloadResponse(
            ready=True,
            download_url=f"/api/v1/projects/{project_id}/download/{fmt.id}"
            f"?{urlencode(options.model_dump())}",
        )

    # Check if a render job for this exact output is already in flight
    # (deduplication: avoid enqueuing the same work twice).
    result = await session.execute(
        select(Job)
        .where(Job.project_id == proj.id)
        .where(Job.type == "rendering")
        .where(Job.status.in_(ACTIVE_JOB_STATUSES))
        .order_by(Job.created_at.desc())
    )
    for existing_job in result.scalars().all():
        if (
            existing_job.metadata_json
            and existing_job.metadata_json.get("render_hash") == render_hash
        ):
            return JSONResponse(
                status_code=202,
                content=DownloadResponse(ready=False, job_id=str(existing_job.id)).model_dump(),
            )

    # Only where a NEW render is enqueued, not on a cache hit or a dedup, where
    # no fresh work begins.
    estimated_frames = (
        float(round(float(proj.video_duration) * inputs.fps)) if proj.video_duration else 0.0
    )
    decision = resolve_policy().check(user, KIND_RENDER, estimated_frames)
    if not decision.allowed:
        raise ApiError.NOT_ENTITLED.exc(decision.reason)

    # Cache MISS: enqueue a new render job.
    job = Job(
        project_id=proj.id,
        user_id=user.id,
        type="rendering",
        status="pending",
        metadata_json={
            "format_id": fmt.id,
            "options": options.model_dump(),
            "render_hash": render_hash,
        },
    )
    session.add(job)
    await session.flush()

    from app.tasks.render import render_video

    async_result = render_video.delay(str(job.id), str(proj.id), body.format, options.model_dump())
    job.celery_task_id = async_result.id
    await session.flush()

    return JSONResponse(
        status_code=202,
        content=DownloadResponse(ready=False, job_id=str(job.id)).model_dump(),
    )


@router.get(
    "/{project_id}/download/{format_id}",
    response_class=StreamingResponse,
    responses={
        200: {"content": {"video/*": {}}},
        **ApiError.docs(
            ApiError.NOT_RENDERED, ApiError.FORMAT_NOT_FOUND, ApiError.PROJECT_NOT_FOUND
        ),
    },
    summary="Download rendered video",
)
async def download_render(
    proj: Annotated[Project, Depends(get_owned_project)],
    format_id: Annotated[str, Path()],
    options: Annotated[RenderOptions, Query()],
    request: Request,
) -> StreamingResponse:
    """Stream a cached rendered video.

    Uses the content-addressed hash to locate the object. Returns 404 if
    the render has not been completed yet for this format + current content.
    """
    project_id = proj.id
    fmt = get_format(format_id)
    if fmt is None:
        raise ApiError.FORMAT_NOT_FOUND.exc(f"Unknown format '{format_id}'")

    if proj.transcript is None:
        raise ApiError.NOT_RENDERED.exc("No transcript, cannot have a render")

    # How a client from before backgrounds (the npm package up to 1.5) names the green file it asked
    # for, outside the schema, which names it `background`.
    if request.query_params.get("green_screen") == "true" and options.background == "video":
        options = options.model_copy(update={"background": "green"})
    render_hash = resolve_render_inputs(proj, options).hash_for(fmt.id)

    output_key = render_object_key(str(project_id), fmt.id, render_hash, fmt.extension)

    range_header = request.headers.get("range")
    try:
        response = await _stream_s3_object(output_key, range_header)
    except s3.ObjectNotFoundError:
        raise ApiError.NOT_RENDERED.exc(
            f"Render not available for format '{format_id}' with current content"
        ) from None
    response.headers["Content-Disposition"] = (
        f'attachment; filename="opencaptions-{project_id}{fmt.extension}"'
    )
    # Override the generic content-type from S3 with the format's correct MIME
    response.media_type = fmt.mime
    return response


# Source video proxy + export endpoints


@router.get(
    "/{project_id}/source",
    response_class=StreamingResponse,
    responses={
        200: {"content": {"video/*": {}}},
        404: {
            "model": ErrorResponse,
            "description": "Project not found (`error: project_not_found`) or has no source video (`error: no_video`)",
        },
    },
    summary="Stream source video",
)
async def get_project_source(
    proj: Annotated[Project, Depends(get_owned_project_light)],
    request: Request,
) -> StreamingResponse:
    """Stream the original uploaded video.

    Used by the editor preview. Honors HTTP Range so the
    `<video>` element can seek without downloading the whole file.
    """
    if not proj.video_storage_key:
        raise ApiError.SOURCE_VIDEO_MISSING.exc()

    try:
        return await _stream_s3_object(proj.video_storage_key, request.headers.get("range"))
    except s3.ObjectNotFoundError:
        raise ApiError.SOURCE_VIDEO_MISSING.exc() from None


@router.get(
    "/{project_id}/thumbnail",
    response_class=Response,
    responses={
        200: {"content": {"image/jpeg": {}}, "description": "Project poster frame (JPEG)"},
        **ApiError.docs(ApiError.PROJECT_NOT_FOUND, ApiError.NO_THUMBNAIL),
    },
    summary="Get project thumbnail",
)
async def get_project_thumbnail(
    proj: Annotated[Project, Depends(get_owned_project_light)],
) -> Response:
    """Return the poster frame as a JPEG, or 404."""
    key = f"projects/{proj.id}/thumbnail.jpg"
    try:
        data = await asyncio.to_thread(s3.get_object_bytes, key)
    except s3.ObjectNotFoundError:
        raise ApiError.NO_THUMBNAIL.exc() from None
    return Response(
        content=data,
        media_type="image/jpeg",
        headers={"Cache-Control": "private, max-age=300"},
    )


@router.get(
    "/{project_id}/exports",
    response_model=ExportsResponse,
    responses={**ApiError.docs(ApiError.PROJECT_NOT_FOUND, ApiError.NO_TRANSCRIPT)},
    summary="List export options",
)
async def get_project_exports(
    proj: Annotated[Project, Depends(get_owned_project)],
) -> ExportsResponse:
    """Return ready-to-download links for every available export format.

    Video exports use content-addressed caching: `ready` reflects whether
    the hash-named object currently exists in storage for each format.
    """
    project_id = proj.id
    if proj.transcript is None:
        raise ApiError.NO_TRANSCRIPT.exc()

    base = f"/api/v1/projects/{project_id}"

    # Compute the render hash once (shared across formats except format_id)
    render_inputs = resolve_render_inputs(proj)

    # What is ready: one listing of the project's renders (pruning keeps about one per
    # format), not a request per format.
    stored = set(await asyncio.to_thread(s3.list_prefix, renders_prefix(str(project_id))))
    video_exports = []
    for fmt in all_formats():
        exists = render_inputs.object_key_for(str(project_id), fmt) in stored
        video_exports.append(
            VideoExportOption(
                format=fmt.id,
                label=fmt.label,
                ready=exists,
                download_url=f"{base}/download/{fmt.id}",
                note=fmt.note,
                transparent=fmt.transparent,
            )
        )

    return ExportsResponse(
        video=video_exports,
        choices=ExportChoices(
            resolutions=available_resolutions(proj),
            source_resolution=source_short_side(proj),
            frame_rates=available_frame_rates(proj),
            source_fps=float(proj.video_fps) if proj.video_fps else None,
        ),
        subtitles=SubtitleExportLinks(
            srt=f"{base}/export.srt",
            vtt=f"{base}/export.vtt",
            json_url=f"{base}/export.json",
        ),
    )


@router.get(
    "/{project_id}/export.srt",
    response_class=PlainTextResponse,
    responses={
        **ApiError.docs(
            ApiError.PROJECT_NOT_FOUND, ApiError.NO_TRANSCRIPT, ApiError.ENGINE_UNAVAILABLE
        )
    },
    summary="Export SRT subtitles",
)
async def export_srt(
    proj: Annotated[Project, Depends(get_owned_project)],
) -> Response:
    """Download the captions as an SRT subtitle file."""
    return await _subtitle_file(proj, "srt", "application/x-subrip")


@router.get(
    "/{project_id}/export.vtt",
    response_class=PlainTextResponse,
    responses={
        **ApiError.docs(
            ApiError.PROJECT_NOT_FOUND, ApiError.NO_TRANSCRIPT, ApiError.ENGINE_UNAVAILABLE
        )
    },
    summary="Export VTT subtitles",
)
async def export_vtt(
    proj: Annotated[Project, Depends(get_owned_project)],
) -> Response:
    """Download the captions as a WebVTT subtitle file."""
    return await _subtitle_file(proj, "vtt", "text/vtt")


@router.get(
    "/{project_id}/export.json",
    responses={**ApiError.docs(ApiError.PROJECT_NOT_FOUND, ApiError.NO_TRANSCRIPT)},
    summary="Export JSON transcript",
)
async def export_json(
    proj: Annotated[Project, Depends(get_owned_project)],
) -> Response:
    """Download the full transcript as a structured JSON file."""
    transcript = _require_transcript(proj)
    # The loudness is for drawing, not for reading.
    body = (
        json.dumps(transcript.model_dump(exclude={"loudness"}), indent=2, ensure_ascii=False) + "\n"
    )
    return Response(
        content=body,
        media_type="application/json",
        headers={"Content-Disposition": f'attachment; filename="transcript-{proj.id}.json"'},
    )


async def _subtitle_file(
    proj: Project, format: subtitles.SubtitleFormat, media_type: str
) -> Response:
    """The captions as the engine writes them: the lines the video shows, shifted by the offset."""
    transcript = _require_transcript(proj)
    words_per_line = int((proj.style_config or {}).get("words_per_line") or 3)
    try:
        body = await subtitles.subtitles(
            transcript.model_dump(),
            words_per_line=words_per_line,
            caption_offset_ms=proj.caption_offset_ms,
            format=format,
        )
    except subtitles.EngineUnavailableError as e:
        logger.error("subtitles: %s", e)
        raise ApiError.ENGINE_UNAVAILABLE.exc(
            "The caption engine did not answer; try again."
        ) from e
    return Response(
        content=body,
        media_type=media_type,
        headers={"Content-Disposition": f'attachment; filename="captions-{proj.id}.{format}"'},
    )


def _require_transcript(proj: Project) -> Transcript:
    """The project's transcript, as stored."""
    if proj.transcript is None:
        raise ApiError.NO_TRANSCRIPT.exc()
    return Transcript.model_validate(dict(proj.transcript))


async def _stream_s3_object(key: str, range_header: str | None) -> StreamingResponse:
    """Stream an S3 object, optionally honoring an HTTP Range header.

    boto3's GetObject supports Range natively, which lets the browser seek. A missing
    key raises ObjectNotFoundError for the caller to name; a range outside the file is 416.
    """
    try:
        obj = await asyncio.to_thread(s3.open_object, key, range_header)
    except s3.RangeNotSatisfiableError:
        raise ApiError.RANGE_NOT_SATISFIABLE.exc() from None

    body = obj["Body"]
    content_type = obj.get("ContentType") or "application/octet-stream"
    content_length = obj.get("ContentLength")

    headers: dict[str, str] = {"Accept-Ranges": "bytes"}
    if "ContentRange" in obj:
        headers["Content-Range"] = obj["ContentRange"]
    if content_length is not None:
        headers["Content-Length"] = str(content_length)

    status_code = 206 if range_header and "ContentRange" in obj else 200

    def _iter() -> Iterator[bytes]:
        try:
            while True:
                chunk = body.read(64 * 1024)
                if not chunk:
                    return
                yield chunk
        finally:
            body.close()

    return StreamingResponse(
        _iter(),
        status_code=status_code,
        media_type=content_type,
        headers=headers,
    )
