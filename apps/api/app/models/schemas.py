"""Pydantic schemas for API I/O. Single source of truth for OpenAPI codegen."""

from datetime import datetime
from typing import Annotated, Any, Literal
from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    StringConstraints,
    field_validator,
    model_validator,
)
from pydantic.config import JsonDict

# Transcript primitives


def _no_default(schema: JsonDict) -> None:
    """Leaves a field's default out of the schema, for a field that is only sent when set."""
    schema.pop("default", None)


class Word(BaseModel):
    """One word with start/end timestamps."""

    text: str
    start: float = Field(ge=0.0, description="seconds from start of audio")
    end: float = Field(ge=0.0, description="seconds from start of audio")
    confidence: float = Field(default=1.0, ge=0.0, le=1.0)
    # Left out unless set, so a transcript nobody marked is written as it always was (and the
    # render hash of a project saved again does not change). The schema shows no default, so the
    # generated types say what is sent: the field is there only when it is true.
    emphasis: bool = Field(
        default=False,
        exclude_if=lambda on: not on,
        description="Marked to stand out: the word is set larger than its line, in every look",
        json_schema_extra=_no_default,
    )


class TranscriptSegment(BaseModel):
    """A logical segment of words (typically a phrase or line)."""

    id: str
    words: list[Word]
    start: float = Field(ge=0.0)
    end: float = Field(ge=0.0)
    text: str


class Loudness(BaseModel):
    """How loud the voice is through the video, measured once from its audio for the pulse look.

    ``rate`` levels a second from the video's start, each a byte (0 silence, 255 its loudest
    words) as base64. The engine's ``loudness.rs`` says how it is measured.
    """

    rate: int = Field(ge=1, le=240)
    values: str = Field(max_length=24 * 3600 * 240 * 4 // 3 + 4)


class Transcript(BaseModel):
    """A full transcript stored as JSONB on Project.transcript."""

    schema_version: int = 1
    language: str = Field(default="en", description="ISO 639-1 language code")
    language_detection: Literal["auto", "manual"] = "auto"
    duration: float = Field(ge=0.0)
    segments: list[TranscriptSegment]
    # Left out while absent, so a transcript stored before it existed is stored the same.
    loudness: Loudness | None = Field(
        default=None,
        exclude_if=lambda v: v is None,
        description="The voice's loudness, once measured (for the pulse look)",
    )


# Auth & users

# The bar every new password is held to, at registration, on reset and on change. The web checks the
# same length before sending (`authValidation.ts`).
NewPassword = Annotated[str, Field(min_length=8, max_length=1024)]


class UserRead(BaseModel):
    """Public user shape returned everywhere. NEVER includes password_hash."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    email: str
    created_at: datetime


class AuthStatus(BaseModel):
    """Unauthenticated bootstrap probe for the SPA (GET /auth/status)."""

    setup_required: bool = Field(
        description="True when no account exists yet, the SPA should offer first-run signup."
    )
    registration_enabled: bool = Field(
        description="Whether self-service signup is allowed beyond the first account."
    )
    hosted_mode: bool = Field(
        description="True when an operator runs this instance for other people. The SPA "
        "then hides self-hoster surfaces (runtime details, per-job model choice); the API "
        "enforces the same restrictions regardless of what the client shows."
    )
    reset_available: bool = Field(
        description="Whether self-service password reset is available (SMTP is configured). "
        "When false the SPA hides the flow and recovery is the host CLI script. Reveals no "
        "SMTP settings, only this boolean."
    )


class RegisterRequest(BaseModel):
    """POST /auth/register body."""

    email: str = Field(min_length=3, max_length=320)
    password: NewPassword

    @field_validator("email")
    @classmethod
    def _normalize_email(cls, v: str) -> str:
        # Emails are stored and compared normalised to lowercase so that
        # A@x.com and a@x.com resolve to the same account.
        v = v.strip().lower()
        if "@" not in v or v.startswith("@") or v.endswith("@"):
            raise ValueError("Invalid email address")
        return v


class LoginRequest(BaseModel):
    """POST /auth/login body."""

    email: str = Field(min_length=3, max_length=320)
    password: str = Field(min_length=1, max_length=1024)

    @field_validator("email")
    @classmethod
    def _normalize_email(cls, v: str) -> str:
        return v.strip().lower()


class AuthResponse(BaseModel):
    """Returned by register/login/me: the user plus the session's CSRF token."""

    user: UserRead
    csrf_token: str = Field(description="Echo back as the X-CSRF-Token header on unsafe requests.")


class PasswordResetRequest(BaseModel):
    """POST /auth/password-reset body: request a reset link by email."""

    email: str = Field(min_length=3, max_length=320)

    @field_validator("email")
    @classmethod
    def _normalize_email(cls, v: str) -> str:
        # Normalise like login: lenient, since the response must never reveal
        # whether the address is valid or registered.
        return v.strip().lower()


class PasswordResetConfirm(BaseModel):
    """POST /auth/password-reset/confirm body.

    Password constraints mirror RegisterRequest, so a reset is held to the same bar.
    """

    token: str = Field(min_length=1, max_length=512)
    password: NewPassword


# Style config


class StyleConfig(BaseModel):
    """Caption styling parameters."""

    # The defaults are the first built-in preset, Purple Punch (tests/test_presets.py).
    font: str = Field(
        default="Poppins", description="Font family: a bundled one, or any Google Fonts family"
    )
    font_size: int = Field(
        default=64,
        ge=12,
        le=300,
        description="Letter size in pixels on a 1920-pixel-high frame; scales with the video's "
        "height",
    )
    text_color: str = Field(
        default="#FFFFFF", pattern=r"^#[0-9A-Fa-f]{6}$", description="Colour of the letters"
    )
    highlight_colors: list[Annotated[str, Field(pattern=r"^#[0-9A-Fa-f]{6}$")]] = Field(
        default=["#7C3AED"],
        min_length=1,
        max_length=4,
        description="What the animation paints in; the first is the primary. A look that marks each "
        "word takes them in turn, a single shape (the sliding box, the bar) is the primary, and a "
        "sweep runs through all",
    )
    background: Literal["none", "solid", "pill", "square"] = Field(
        default="none", description="A shape behind each line"
    )
    background_color: str = Field(
        default="#000000",
        pattern=r"^#[0-9A-Fa-f]{6}$",
        description="Colour of the background shape",
    )
    background_opacity: float = Field(
        default=0.0, ge=0.0, le=1.0, description="Opacity of the background shape"
    )
    position_x: float = Field(
        default=0.5,
        ge=0.0,
        le=1.0,
        description="Where the caption block sits across the frame, 0 left to 1 right; what it "
        "anchors depends on align",
    )
    position_y: float = Field(
        default=0.84,
        ge=0.0,
        le=1.0,
        description="The caption block's centre down the frame, 0 top to 1 bottom",
    )
    animation: Literal[
        "word_highlight",
        "highlight_box",
        "word_pop",
        "word_fade",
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
        "glint",
        "weight",
        "saber",
        "signal",
        "trailer",
        "marker",
        "decode",
        "rays",
        "echo",
        "reveal",
        "depth",
        "liquid",
        "elastic",
        "split",
        "block",
        "beat",
        "flap",
        "count",
        "scroll",
        "reel",
        "fill",
        "snap",
        "pulse",
        "knockout",
        "mirror",
        "fold",
        "embers",
        "shatter",
        "spray",
        "resolve",
        "morph",
        "ripple",
    ] = Field(
        default="highlight_slide",
        description="How words move as they are said. word_highlight: the word takes the highlight "
        "colour. highlight_box: a box springs in behind it. word_pop: it grows for a moment. "
        "word_fade: it brightens, then dims. word_sweep: the colour fills it left to right. "
        "word_underline: an underline is drawn under it. typewriter: typed letter by letter. none: "
        "nothing moves. word_bounce: it jumps and leans. lyric_focus: the line is dim and the word "
        "comes into focus. highlight_slide: one box slides from word to word. line_bar: a bar under "
        "the line fills. stickers: each word on a tilted label. word_press: the word lifts off an "
        "extrusion. letter_rise: letters rise into place. word_slam: words slam in. drift: words "
        "fade in from a blur and the line floats. blur_in: words come out of a blur. The composed "
        "looks, built from light, motion blur and mattes: glint (snaps in, gold, a light sweep), "
        "weight (the type swells from hairline to black), saber (a glowing stroke writes it), "
        "signal (a glitch), trailer (a film title card), marker (a highlighter swipe), decode "
        "(letters decrypt), rays (light pours out), echo (outlined afterimages), reveal (rises from "
        "a rule), depth (a focus pull), liquid (molten metal), elastic (a stretching pill), split "
        "(two halves), block (a box reveal), beat (one word at a time), flap (a departures "
        "board), count (numbers roll), scroll (the line glides), reel (words roll through a slot), "
        "fill (fills like water), snap (snaps in from a streak), pulse (follows the voice's "
        "loudness), knockout (cut out of a block), mirror (a reflection), fold (unfolds like "
        "paper), embers (each word burns away into sparks), shatter (one word at a time, the one "
        "before breaks into shards), spray (sprayed on through a stencil, with drips), resolve "
        "(sharpens out of pixel blocks), morph (each line melts into the next), "
        "ripple (each word sends a wave through the letters)",
    )
    words_per_line: int = Field(default=3, ge=1, le=10, description="Words shown at once")
    word_spacing: float = Field(
        default=0.0, ge=0.0, le=1.0, description="Extra gap between words, in font sizes"
    )
    stroke_width: float = Field(
        default=0.0, ge=0.0, le=10.0, description="Outline around the letters (0 for none)"
    )
    stroke_color: str = Field(
        default="#000000", pattern=r"^#[0-9A-Fa-f]{6}$", description="Colour of the outline"
    )
    shadow_blur: float = Field(default=10.0, ge=0.0, le=20.0, description="Softness of the shadow")
    shadow_color: str = Field(
        default="#000000A0",
        pattern=r"^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$",
        description="Colour of the shadow, with an optional alpha channel",
    )
    shadow_offset_x: float = Field(
        default=0.0,
        ge=-40.0,
        le=40.0,
        description="Where the shadow falls across, in the units of its blur. With no blur it is "
        "solid and drawn as an extrusion: the outline carried on out to the offset",
    )
    shadow_offset_y: float = Field(
        default=0.0,
        ge=-40.0,
        le=40.0,
        description="Where the shadow falls down, as shadow_offset_x",
    )
    glow_blur: float = Field(
        default=0.0,
        ge=0.0,
        le=40.0,
        description="A halo of glow_color around the letters (0 for none): the neon look",
    )
    glow_color: str = Field(
        default="#FFFFFF",
        pattern=r"^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$",
        description="Colour of the glow",
    )
    text_case: Literal["none", "upper"] = Field(
        default="none", description="'upper' sets every word in capitals"
    )
    italic: bool = Field(default=False, description="Letters leaned to the right")
    fill_colors: list[Annotated[str, Field(pattern=r"^#[0-9A-Fa-f]{6}$")]] = Field(
        default=[],
        max_length=4,
        description="A vertical gradient over each word's letters, top to baseline; empty is "
        "text_color",
    )
    extrude_shade: float = Field(
        default=0.0,
        ge=0.0,
        le=1.0,
        description="How much a solid shadow (an extrusion) darkens from the front to the back",
    )
    extrude_back: str = Field(
        default="#00000000",
        pattern=r"^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$",
        description="The colour the back of an extrusion fades to from shadow_color; transparent "
        "for none",
    )
    align: Literal["center", "left", "right", "justify"] = Field(
        default="center",
        description="How the rows sit in the block, and what position_x anchors: the block's "
        "centre, or for left and right its edge. justify is a poster: short rows, each scaled to "
        "the widest one's width",
    )
    letter_spacing: float = Field(
        default=0.0,
        ge=-0.2,
        le=1.0,
        description="Extra space after each letter, in font sizes (negative tightens)",
    )
    stretch: float = Field(
        default=1.0,
        ge=0.5,
        le=2.0,
        description="How much wider (or narrower, below 1) the letters are drawn than the face",
    )
    blend: Literal[
        "normal",
        "darken",
        "multiply",
        "lighten",
        "screen",
        "color_dodge",
        "overlay",
        "hard_light",
        "difference",
        "exclusion",
    ] = Field(
        default="normal",
        description="How the captions' colours mix with the video under them, as Photoshop's "
        "layer blend modes do (white in difference inverts it). A video made with a blend is SDR, "
        "and a green screen draws the captions over it",
    )
    floating: float = Field(
        default=0.0,
        ge=0.0,
        le=1.0,
        description="How much the captions float, with any animation: a slow, smooth wander in "
        "place, turning and breathing a little, that carries on from one caption to the next, and "
        "each caption grows in. 0 is still",
    )

    @model_validator(mode="before")
    @classmethod
    def _from_layout(cls, data: Any) -> Any:
        """Styles saved before `align` have `layout`, whose `stack` is now `justify`."""
        if isinstance(data, dict) and "layout" in data:
            data = dict(data)
            layout = data.pop("layout")
            if layout not in ("line", "stack"):
                raise ValueError("layout must be line or stack")
            if layout == "stack":
                data.setdefault("align", "justify")
        return data


# Project + Job


class JobStatus(BaseModel):
    """Job state surfaced to API clients."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    project_id: UUID | None = Field(
        default=None,
        description="The project the job works on; null for a transcription made through "
        "POST /transcriptions, which has none",
    )
    type: Literal["transcription", "rendering"]
    status: Literal["pending", "running", "completed", "failed", "cancelled"]
    progress: float = 0.0
    message: str | None = None
    error: str | None = None
    created_at: datetime
    updated_at: datetime


class ProjectStatus(BaseModel):
    """Project + nested transcript/style. Returned by GET /projects/{id}."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    title: str
    transcript: Transcript | None = None
    style_config: StyleConfig | None = None
    caption_offset_ms: int = Field(
        default=0,
        ge=-2000,
        le=2000,
        description="Global caption timing offset in milliseconds (positive = captions "
        "shown later, negative = earlier). Applied to every caption timing against the "
        "fixed audio track; does not re-transcribe.",
    )
    video_storage_key: str | None = None
    # rendered_storage_key and rendered_at removed, render cache is now
    # content-addressed in storage; freshness is a HEAD request, not a DB column.
    # Source-video metadata, probed at upload.
    video_width: int | None = None
    video_height: int | None = None
    video_fps: float | None = None
    video_duration: float | None = None
    created_at: datetime
    updated_at: datetime
    # Latest non-terminal job for this project (pending or running).
    # Lets the editor restore progress UI after a page refresh without a
    # separate /jobs query. Null when no job is in flight.
    active_job: "JobStatus | None" = None


class ProjectListItem(BaseModel):
    """Lighter project shape for list endpoints."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    title: str
    # Not stored: read from the project's transcript and its transcription jobs.
    status: Literal["draft", "transcribing", "transcribed", "failed"]
    video_size_bytes: int | None = None
    created_at: datetime
    updated_at: datetime


class ProjectList(BaseModel):
    items: list[ProjectListItem]
    total: int
    page: int
    per_page: int


# Request bodies


class ProjectUpdate(BaseModel):
    """PATCH /projects/{id} body. All fields optional."""

    title: str | None = Field(default=None, min_length=1, max_length=255)
    transcript: Transcript | None = None
    style_config: StyleConfig | None = None
    caption_offset_ms: int | None = Field(
        default=None,
        ge=-2000,
        le=2000,
        description="Global caption timing offset in milliseconds (positive = later, "
        "negative = earlier). Omit to leave unchanged.",
    )


class TranscribeRequest(BaseModel):
    """POST /projects/{id}/transcribe body."""

    provider: Literal["local", "openai", "opencaptions"] | None = None
    model: str | None = None
    language: str = Field(default="auto", description="'auto' or ISO 639-1 code")


ExportResolution = Literal["original", "2160", "1080", "720"]
# Capped at 60 (render_formats): a pathological rate would make a render take unbounded time.
ExportFrameRate = Literal["original", "30", "60"]


class RenderOptions(BaseModel):
    """How a video is saved, beside its format. A choice above the source's is the source's."""

    resolution: ExportResolution = Field(
        default="original", description="The short side in pixels, or the source's size"
    )
    frame_rate: ExportFrameRate = Field(
        default="original", description="Frames per second, or the source's rate"
    )
    background: Literal["video", "green", "transparent"] = Field(
        default="video",
        description="What the captions are laid over: the video, solid green to key out, or "
        "nothing, the captions alone with their transparency (formats that carry it); "
        "over green or nothing, with no sound",
    )

    @model_validator(mode="before")
    @classmethod
    def _green_screen_is_a_green_background(cls, data: Any) -> Any:
        """Older clients (the npm package up to 1.5) ask for green with `green_screen: true`."""
        if isinstance(data, dict) and data.get("green_screen") is True and "background" not in data:
            return {**data, "background": "green"}
        return data


class RenderRequest(RenderOptions):
    """POST /projects/{id}/download body: request a render in a specific format."""

    format: str = Field(description="Format id from the format registry (mp4, mp4-hevc, webm, mov)")


# Health endpoint


class ServiceHealth(BaseModel):
    """Individual service health status."""

    database: Literal["ok", "down"]
    redis: Literal["ok", "down"]
    storage: Literal["ok", "down"]


class TranscriptionInfo(BaseModel):
    """Resolved transcription device and provider config."""

    device: str = Field(description="Resolved device actually in use (cpu, cuda:0)")
    compute_type: str = Field(
        description="Resolved compute type actually in use (int8, float16, float32)"
    )
    default_provider: str = Field(description="Transcription provider (local or openai)")
    default_model: str = Field(description="Whisper model size")
    requested_device: str = Field(
        description="Value of WHISPER_DEVICE before resolution (auto, cpu, cuda)"
    )
    requested_compute_type: str = Field(
        description="Value of WHISPER_COMPUTE_TYPE before resolution"
    )
    device_fallback_reason: str | None = Field(
        default=None, description="Why device differs from requested (null when they match)"
    )
    compute_type_fallback_reason: str | None = Field(
        default=None, description="Why compute type differs from requested (null when they match)"
    )


class HealthResponse(BaseModel):
    """Liveness and readiness probe. Always 200.

    Hosted mode withholds the per-service and transcription breakdowns (null),
    since they describe someone else's infrastructure.
    """

    status: Literal["ok", "degraded"] = Field(
        description="'ok' when all services are reachable, 'degraded' otherwise"
    )
    version: str
    services: ServiceHealth | None = Field(
        default=None, description="Per-service status. Null in hosted mode."
    )
    transcription: TranscriptionInfo | None = Field(
        default=None, description="Resolved transcription runtime. Null in hosted mode."
    )


# Settings endpoints


class LanguageOption(BaseModel):
    """A single supported transcription language."""

    code: str = Field(description="ISO 639-1 language code")
    label: str = Field(description="Human-readable English label")


class ModelFacts(BaseModel):
    """What was measured of a speech model (docs/project/speech-model-benchmarks.md), to choose one
    for a language."""

    error_rates: dict[str, float] = Field(
        description="Word error rate in percent per ISO 639-1 code (character error rate for ja "
        "and zh) on FLEURS test clips, 20 per language; lower is better, and differences under 2 "
        "points are noise. A language that is missing was not measured."
    )
    measured_on: str = Field(description="The machine and build the rates were measured on")
    relative_speed: float = Field(
        description="Speed against Whisper Large v3 Turbo on the same CPU, on long recordings; "
        "approximate"
    )
    download_mb: int = Field(description="Its files, downloaded on first use")
    strengths: str
    limits: str


class ModelOption(BaseModel):
    """A selectable local speech model."""

    id: str = Field(description="The model's identifier (e.g. large-v3-turbo, parakeet-ultra)")
    label: str = Field(description="Human-readable label")
    note: str = Field(
        description="Size/speed tradeoff hint, a bigger model means a larger "
        "first-run download and slower CPU transcription."
    )
    languages: list[str] | None = Field(
        default=None,
        description="ISO 639-1 codes the model transcribes; null when it takes any language "
        "Whisper does.",
    )
    recommended_for: list[str] | None = Field(
        default_factory=list,
        description="ISO 639-1 codes to recommend the model for; null for any language it covers that no "
        "other model names (the model to fall back on); empty, never.",
    )
    facts: ModelFacts | None = Field(
        default=None,
        description="What was measured of it, to judge it for a language; null when it was not "
        "measured",
    )


class TranscriptionCapabilities(BaseModel):
    """GET /transcription/capabilities: what this instance transcribes with and accepts."""

    api_version: int = Field(
        description="Version of the transcription API. A client refuses a major version it "
        "does not know."
    )
    instance_name: str = Field(description="A name to show for this instance")
    models: list[ModelOption] = Field(
        description="Models a request may name, ascending in size; empty when the instance "
        "fixes the model (hosted mode)"
    )
    default_model: str | None = Field(description="The model used when a request names none")
    languages: list[LanguageOption]
    max_upload_mb: int
    max_duration_s: int
    result_ttl_h: int = Field(
        description="Hours a finished transcript can be fetched before it is deleted"
    )
    hosted_mode: bool


class TranscriptionCreated(BaseModel):
    """POST /transcriptions: the job to watch, at GET /jobs/{job_id}."""

    job_id: UUID


class TranscriptionSettings(BaseModel):
    """Transcription configuration block."""

    provider: str = Field(
        description="Active transcription provider (local, openai or opencaptions)"
    )
    remote_url: str | None = Field(
        default=None,
        description="Where the `opencaptions` provider sends audio: another OpenCaptions "
        "backend's address. Null when none is configured, and in hosted mode.",
    )
    remote_configured: bool = Field(
        default=False,
        description="Whether a remote OpenCaptions backend is configured (its URL and key "
        "are both set), i.e. whether the `opencaptions` provider can be chosen. The key "
        "itself is never exposed.",
    )
    model: str | None = Field(
        description="Configured default model identifier. Matches one of "
        "`available_models[].id` unless overridden to a custom model path. Null in "
        "hosted mode, where the model is fixed and not the user's concern."
    )
    device: str | None = Field(
        description="Torch device (cpu, cuda, mps). Null in hosted mode: the hardware is "
        "the operator's business."
    )
    openai_configured: bool = Field(
        description="Whether an OpenAI API key is configured, i.e. whether the OpenAI "
        "provider can be chosen. The key itself is never exposed, only this boolean. "
        "Always false in hosted mode, where the provider is fixed and not selectable."
    )
    supported_languages: list[LanguageOption] = Field(
        description="Languages the transcription engine supports, sorted by label. "
        "Does not include 'auto', that is a mode, not a language."
    )
    available_models: list[ModelOption] = Field(
        description="Local Whisper model sizes faster-whisper accepts, in ascending-size "
        "order. The `model` field above is the configured default and identifies which "
        "of these is currently in use. Empty in hosted mode, where the model is fixed."
    )


class LimitsSettings(BaseModel):
    """Upload and duration limits."""

    max_upload_size_mb: int
    max_video_duration_s: int


class SavedLookCreate(BaseModel):
    """A look to keep: the name it is listed under and the style it applies."""

    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=60)]
    config: StyleConfig


class SavedLookRead(BaseModel):
    """A saved look, as listed: newest first."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    name: str
    config: StyleConfig
    created_at: datetime


class ApiKeyCreate(BaseModel):
    """A name to tell the key apart by, such as where it is used."""

    name: str = Field(min_length=1, max_length=100)


class ApiKeyRead(BaseModel):
    """A key as listed: never the key itself, only its first characters."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    name: str
    prefix: str
    created_at: datetime
    last_used_at: datetime | None


class ApiKeyCreated(ApiKeyRead):
    """A newly minted key. ``key`` is shown this once and cannot be recovered."""

    key: str


class AppSettingsResponse(BaseModel):
    """Application settings. Secrets are exposed only as booleans, never values."""

    transcription: TranscriptionSettings
    limits: LimitsSettings
    registration_enabled: bool = Field(
        description="Whether self-service signup is allowed beyond the first account. "
        "Environment configuration (REGISTRATION_ENABLED), read-only over the API."
    )
    hosted_mode: bool = Field(
        description="Whether this instance runs in hosted posture (HOSTED_MODE). "
        "Mirrors AuthStatus.hosted_mode for clients that already hold settings."
    )


# Export and download endpoints


class VideoExportOption(BaseModel):
    """One available video export format with cache status."""

    format: str = Field(description="Format id (mp4, mp4-hevc, webm, mov)")
    label: str = Field(description="Human-readable format label")
    ready: bool = Field(description="Whether the rendered file is already cached in storage")
    download_url: str = Field(description="Relative URL to download the rendered file")
    note: str | None = Field(default=None, description="Optional note about the format")
    transparent: bool = Field(
        default=False, description="Whether the captions can be saved alone over nothing in it"
    )


class ExportChoices(BaseModel):
    """The size and frame-rate choices this project's video offers: its own, and lower ones."""

    resolutions: list[ExportResolution]
    frame_rates: list[ExportFrameRate]
    source_resolution: int = Field(
        description="The short side of the source's picture, in pixels: what 'original' is"
    )
    source_fps: float | None = Field(default=None, description="The source's frame rate")


class SubtitleExportLinks(BaseModel):
    """URLs for subtitle export formats."""

    model_config = ConfigDict(populate_by_name=True)

    srt: str
    vtt: str
    json_url: str = Field(alias="json", serialization_alias="json")


class ExportsResponse(BaseModel):
    """Available exports: every video format with its cache status and subtitle links."""

    video: list[VideoExportOption]
    choices: ExportChoices
    subtitles: SubtitleExportLinks


class DownloadResponse(BaseModel):
    """Response from POST /projects/{id}/download.

    ready=True gives download_url (200); ready=False gives job_id (202).
    """

    ready: bool = Field(description="True if the render is cached and available immediately")
    download_url: str | None = Field(
        default=None,
        description="Relative URL to download the rendered file (populated when ready=True)",
    )
    job_id: str | None = Field(
        default=None,
        description="UUID of the render job (populated when ready=False, status 202)",
    )


class ChangeEmailRequest(BaseModel):
    """PATCH /auth/me/email. The current password is required, so a hijacked
    session cannot move the account to an address the attacker controls."""

    email: str = Field(min_length=3, max_length=320)
    current_password: str = Field(min_length=1)

    @field_validator("email")
    @classmethod
    def _normalize_email(cls, v: str) -> str:
        # Must match RegisterRequest exactly, or a changed address could fail to
        # match the account it was stored against.
        v = v.strip().lower()
        if "@" not in v or v.startswith("@") or v.endswith("@"):
            raise ValueError("Invalid email address")
        return v


class ChangePasswordRequest(BaseModel):
    """PATCH /auth/me/password. Same constraints as registration, so a change
    cannot weaken an account below the bar it was created under."""

    current_password: str = Field(min_length=1)
    new_password: NewPassword


class UsageRead(BaseModel):
    """Work this account has had done, from the durable per-job records."""

    transcription_seconds: float = Field(description="seconds of audio transcribed")
    render_frames: float = Field(description="frames rendered")
    projects: int = Field(description="projects currently owned")


class ErrorResponse(BaseModel):
    """All non-2xx responses follow this shape."""

    error: str = Field(description="machine-readable code, e.g., 'project_not_found'")
    detail: str = Field(description="human-readable description")
    code: int = Field(description="HTTP status code")
    field: str | None = Field(default=None, description="for 422 validation errors")
