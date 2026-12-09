/**
 * The editor preview: the source video with the caption engine drawing over it.
 *
 * Sized to fit its container, in width and height, keeping the video's aspect
 * ratio: a 9:16 video fills the height of its panel, a 16:9 one its width.
 */
import { type ReactNode, useEffect, useMemo, useRef, useState } from "react";
import {
  type ActiveCaption,
  type CaptionRenderer,
  createCaptionRenderer,
  type SceneInput,
  useCaptionEditor,
} from "@/lib/engine";
import { useT } from "@/lib/i18n";
import { previewQueryForSource, probePlaybackSupport } from "@/lib/mediaSupport";
import { useAttachVideo, useVideo } from "@/lib/playback";
import { blockAnchor, EDGE_MARGIN } from "@/lib/presets";
import { useSafeZones, zonesFor } from "@/lib/safeZones";
import { videoSource } from "@/lib/sources";
import { cssBlend } from "@/lib/styleLooks";
import { useThrottledPatch } from "@/lib/useThrottledPatch";
import { useEditorStore } from "@/store/editorStore";
import type { StyleConfig, Transcript } from "@/types";

/** The tallest picture the preview draws, however large and sharp the screen. */
const MAX_SCENE_HEIGHT = 2160;
const FALLBACK_WIDTH = 1080;
const FALLBACK_HEIGHT = 1920;

const EMPTY: Transcript = {
  schema_version: 1,
  language: "en",
  language_detection: "auto",
  duration: 1,
  segments: [],
};

/** How close the caption's centre comes to a centre line of the video before it snaps, in screen pixels. */
const SNAP_PX = 8;

const clamp01 = (v: number): number => Math.min(1, Math.max(0, v));

function sameCaption(a: ActiveCaption | null, b: ActiveCaption | null): boolean {
  if (a === b) return true;
  if (!a || !b) return false;
  // Geometry is fixed per scene, so index + block rect identify it; the pop
  // animation changes neither.
  return (
    a.index === b.index &&
    a.bounds.x === b.bounds.x &&
    a.bounds.y === b.bounds.y &&
    a.bounds.w === b.bounds.w &&
    a.bounds.h === b.bounds.h
  );
}

interface Editing {
  /** The word's flat index across segments, as the engine counts lines. */
  index: number;
  text: string;
  /** Whether the word is marked to stand out. */
  emphasis: boolean;
  left: number;
  top: number;
  width: number;
  height: number;
}

/**
 * Draws the engine's overlay for whatever frame the video is showing, and lets
 * the caption be dragged to reposition it and a word double-clicked to edit it
 * (spaces stay inside it; clearing it deletes the word).
 * Both read the engine's own geometry, so the hit targets match the pixels.
 */
function CaptionCanvas({
  video,
  scene,
  displayWidth,
  displayHeight,
  interactive,
}: {
  video: HTMLVideoElement | null;
  scene: SceneInput;
  displayWidth: number;
  displayHeight: number;
  /** Whether the caption can be dragged and its words edited. */
  interactive: boolean;
}) {
  const t = useT();
  const canvas = useRef<HTMLCanvasElement>(null);
  const [renderer, setRenderer] = useState<CaptionRenderer | null>(null);
  const [active, setActive] = useState<ActiveCaption | null>(null);
  const activeRef = useRef<ActiveCaption | null>(null);
  const [editing, setEditing] = useState<Editing | null>(null);
  // An edit resolves exactly once: Enter/Escape resolve it, and the blur that
  // fires as the input unmounts must then do nothing.
  const resolved = useRef(false);
  const [paused, setPaused] = useState(true);

  const transcript = useEditorStore((s) => s.transcript);
  const setStyle = useEditorStore((s) => s.setStyle);
  const setStyleThrottled = useThrottledPatch<StyleConfig>(setStyle);
  const editTranscript = useEditorStore((s) => s.editTranscript);
  const editor = useCaptionEditor();

  // Frame pixels → on-screen pixels. Width and height share the ratio.
  const k = displayWidth / scene.width;

  useEffect(() => {
    let live = true;
    let made: CaptionRenderer | null = null;
    createCaptionRenderer().then(
      (r) => {
        // Its scene is released with it: the engine is the page's, and outlives a preview.
        if (!live) return r.dispose();
        made = r;
        setRenderer(r);
      },
      (e: unknown) => console.error("caption engine failed to load", e),
    );
    return () => {
      live = false;
      made?.dispose();
    };
  }, []);

  useEffect(() => {
    const ctx = canvas.current?.getContext("2d");
    const v = video;
    if (!renderer || !ctx || !v) return;
    let live = true;
    let ready = false;
    // The line whose geometry `activeRef` holds. A line's boxes do not move within a
    // scene, so they are asked for (several engine calls and copies) only when the line
    // changes, not whenever a word lights up.
    let shownIndex = Number.NaN;
    const draw = (): void => {
      if (!ready) return;
      // Only the rows that changed; the first frame of a scene is all of them.
      const update = renderer.render(v.currentTime);
      if (!update) return;
      ctx.putImageData(update.image, 0, update.top);
      const index = renderer.activeIndex();
      if (index === shownIndex) return;
      shownIndex = index;
      const next = renderer.activeCaption();
      if (!sameCaption(next, activeRef.current)) {
        activeRef.current = next;
        setActive(next);
      }
    };
    // A frame per screen refresh while playing; one draw per seek while paused.
    let frame = 0;
    const loop = (): void => {
      draw();
      frame = v.paused ? 0 : requestAnimationFrame(loop);
    };
    const start = (): void => {
      if (!frame) loop();
    };
    const sync = (): void => setPaused(v.paused);
    const events = ["play", "seeked", "seeking", "pause"] as const;
    for (const e of events) v.addEventListener(e, start);
    v.addEventListener("play", sync);
    v.addEventListener("pause", sync);
    sync();
    renderer
      .loadFont(scene.style.font)
      .then(() => renderer.loadFallbackFonts(scene.transcript))
      .then(
        (fallback_fonts) => {
          if (!live) return;
          renderer.setScene({ ...scene, fallback_fonts });
          if (ctx.canvas.width !== scene.width || ctx.canvas.height !== scene.height) {
            ctx.canvas.width = scene.width;
            ctx.canvas.height = scene.height;
          }
          ready = true;
          draw();
          if (!v.paused) start();
        },
        (e: unknown) => console.error(e),
      );
    return () => {
      live = false;
      cancelAnimationFrame(frame);
      for (const e of events) v.removeEventListener(e, start);
      v.removeEventListener("play", sync);
      v.removeEventListener("pause", sync);
    };
  }, [renderer, scene, video]);

  // Belongs to the gesture, not the scene: every move of a drag changes the style,
  // which rebuilds the scene and re-runs the drawing effect mid-drag.
  const dragFrom = useRef<{ x: number; y: number; px: number; py: number } | null>(null);
  // The guide lines shown while the caption is snapped to one (a share of each axis), if it is.
  const [guides, setGuides] = useState<{ x: number | null; y: number | null }>({
    x: null,
    y: null,
  });

  function onPointerDown(e: React.PointerEvent): void {
    if (editing) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    dragFrom.current = {
      x: e.clientX,
      y: e.clientY,
      px: scene.style.position_x,
      py: scene.style.position_y,
    };
  }
  function onPointerMove(e: React.PointerEvent): void {
    const from = dragFrom.current;
    // No capture means a drag we never started (e.g. the overlay remounted under
    // the pointer after the caption reappeared); ignore it.
    if (!from || !e.currentTarget.hasPointerCapture(e.pointerId)) return;
    const raw = {
      x: clamp01(from.px + (e.clientX - from.x) / displayWidth),
      y: clamp01(from.py + (e.clientY - from.y) / displayHeight),
    };
    // The pull is the engine's, measured against the unsnapped pointer position, so the caption
    // lets go as soon as the pointer does. The block's start, middle and end go to the margins and
    // the centre; down, the margin is the same distance from the edge as across.
    const extentX = active ? (active.bounds.w * k) / displayWidth : 0;
    const extentY = active ? (active.bounds.h * k) / displayHeight : 0;
    const across = editor?.snapAxis(
      raw.x,
      extentX,
      blockAnchor(scene.style.align),
      displayWidth,
      SNAP_PX,
      EDGE_MARGIN,
    ) ?? { position: raw.x, line: null };
    const down = editor?.snapAxis(
      raw.y,
      extentY,
      0.5,
      displayHeight,
      SNAP_PX,
      (EDGE_MARGIN * displayWidth) / displayHeight,
    ) ?? { position: raw.y, line: null };
    setStyleThrottled({ position_x: across.position, position_y: down.position });
    setGuides((g) =>
      g.x === across.line && g.y === down.line ? g : { x: across.line, y: down.line },
    );
  }
  function endDrag(e: React.PointerEvent): void {
    dragFrom.current = null;
    setGuides({ x: null, y: null });
    e.currentTarget.releasePointerCapture(e.pointerId);
  }

  function onDoubleClick(e: React.MouseEvent): void {
    if (!active || !transcript) return;
    video?.pause();
    const box = e.currentTarget.getBoundingClientRect();
    // Pointer → frame pixels (the overlay sits exactly on the caption block).
    const fx = active.bounds.x + (e.clientX - box.left) / k;
    const fy = active.bounds.y + (e.clientY - box.top) / k;
    const j = active.words.findIndex(
      (w) => fx >= w.x && fx <= w.x + w.w && fy >= w.y && fy <= w.y + w.h,
    );
    const word = active.words[j];
    if (!word) return;
    const index = active.index + j;
    const picked = transcript.segments.flatMap((s) => s.words)[index];
    if (!picked) return;
    resolved.current = false;
    setEditing({
      index,
      text: picked.text,
      emphasis: picked.emphasis ?? false,
      left: word.x * k,
      top: word.y * k,
      width: word.w * k,
      height: word.h * k,
    });
  }

  function finishEdit(save: boolean): void {
    if (resolved.current) return;
    resolved.current = true;
    if (save && editing) {
      const { index, text } = editing;
      if (editor) editTranscript((t) => editor.setWord(t, index, text));
    }
    setEditing(null);
  }

  /** Saves the word as typed and turns its mark to stand out on or off. */
  function toggleEmphasis(): void {
    if (resolved.current || !editing) return;
    resolved.current = true;
    const { index, text, emphasis } = editing;
    // A word emptied is removed by the save, and there is nothing left to mark.
    if (editor)
      editTranscript((t) => {
        const saved = editor.setWord(t, index, text);
        return text.trim() ? editor.emphasizeWord(saved, index, !emphasis) : saved;
      });
    setEditing(null);
  }

  const bounds = active && {
    left: active.bounds.x * k,
    top: active.bounds.y * k,
    width: active.bounds.w * k,
    height: active.bounds.h * k,
  };

  return (
    <>
      <canvas
        ref={canvas}
        // Laid over the video with the look's blend, as the export lays it: CSS names the W3C's
        // modes as the engine does, in kebab case.
        style={{ mixBlendMode: cssBlend(scene.style.blend) }}
        className="pointer-events-none absolute inset-0 h-full w-full"
      />
      {guides.x !== null && (
        <div
          data-testid="caption-guide-x"
          style={{ left: `${guides.x * 100}%` }}
          className="pointer-events-none absolute inset-y-0 w-px bg-white/90 shadow-[0_0_0_1px_rgba(0,0,0,0.35)]"
        />
      )}
      {guides.y !== null && (
        <div
          data-testid="caption-guide-y"
          style={{ top: `${guides.y * 100}%` }}
          className="pointer-events-none absolute inset-x-0 h-px bg-white/90 shadow-[0_0_0_1px_rgba(0,0,0,0.35)]"
        />
      )}
      {interactive && bounds && !editing && paused && (
        // Shown only while paused, over the caption alone, so a tap anywhere on the
        // playing video still pauses it.
        <button
          type="button"
          data-testid="caption-handle"
          aria-label={t("Move caption; double-click a word to edit")}
          title={t("Drag to move · double-click a word to edit")}
          onPointerDown={onPointerDown}
          onPointerMove={onPointerMove}
          onPointerUp={endDrag}
          onPointerCancel={endDrag}
          onDoubleClick={onDoubleClick}
          style={bounds}
          className="absolute cursor-move touch-none rounded-sm ring-1 ring-white/0 hover:ring-white/60"
        />
      )}
      {editing && (
        <button
          type="button"
          data-testid="caption-word-emphasis"
          aria-pressed={editing.emphasis}
          // Pressed before the field loses focus, so the blur does not save first.
          onMouseDown={(e) => e.preventDefault()}
          onClick={toggleEmphasis}
          style={{ left: editing.left, top: Math.max(editing.top - 36, 0) }}
          className="absolute rounded-full bg-primary px-3 py-1 font-semibold text-primary-foreground text-xs shadow"
        >
          {editing.emphasis ? t("Remove emphasis") : t("Emphasize")}
        </button>
      )}
      {editing && (
        <input
          // biome-ignore lint/a11y/noAutofocus: the field replaces the word just double-clicked
          autoFocus
          data-testid="caption-word-edit"
          value={editing.text}
          // Spaces are kept as typed; the engine collapses them and keeps it one word.
          onChange={(e) => setEditing({ ...editing, text: e.target.value })}
          onBlur={() => finishEdit(true)}
          onKeyDown={(e) => {
            if (e.key === "Enter") finishEdit(true);
            else if (e.key === "Escape") finishEdit(false);
          }}
          style={{
            left: editing.left,
            top: editing.top,
            width: Math.max(editing.width, 60),
            height: editing.height,
          }}
          className="absolute rounded-sm bg-background px-1 text-center text-foreground outline-hidden ring-2 ring-primary"
        />
      )}
    </>
  );
}

export function CaptionPreview({ interactive = true }: { interactive?: boolean } = {}) {
  const t = useT();
  const project = useEditorStore((s) => s.project);
  const transcript = useEditorStore((s) => s.transcript);
  const style = useEditorStore((s) => s.style);
  const captionOffsetMs = useEditorStore((s) => s.captionOffsetMs);

  // Keyed on the id so unrelated store writes keep the same src and the <video>
  // is never reloaded.
  const projectId = project?.id;
  const videoSrc = projectId ? videoSource(projectId) : "";
  const video = useVideo();
  const attachVideo = useAttachVideo();

  // Fallback for when the server-side probe failed at upload.
  const [clientDims, setClientDims] = useState<{ width: number; height: number } | null>(null);
  // Whether this browser cannot decode the source. Downloads are never gated on it.
  const [previewBlocked, setPreviewBlocked] = useState(false);
  // biome-ignore lint/correctness/useExhaustiveDependencies: reset when the project changes
  useEffect(() => setClientDims(null), [videoSrc]);

  const sourceKey = project?.video_storage_key ?? null;
  useEffect(() => {
    setPreviewBlocked(false);
    const query = previewQueryForSource(sourceKey);
    if (!query) return;
    let cancelled = false;
    probePlaybackSupport(query).then((support) => {
      if (!cancelled && support === "unsupported") setPreviewBlocked(true);
    });
    return () => {
      cancelled = true;
    };
  }, [sourceKey]);

  // The room the preview may fill. The container always renders, so this observer
  // is attached whatever the preview shows, and follows the panel as it is resized.
  const container = useRef<HTMLDivElement>(null);
  const [room, setRoom] = useState({ width: 0, height: 0 });
  useEffect(() => {
    const el = container.current;
    if (!el) return;
    const update = (): void =>
      setRoom((r) =>
        r.width === el.clientWidth && r.height === el.clientHeight
          ? r
          : { width: el.clientWidth, height: el.clientHeight },
      );
    update();
    const ro = new ResizeObserver(update);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const shown = transcript ?? EMPTY;

  const naturalWidth = project?.video_width ?? clientDims?.width ?? FALLBACK_WIDTH;
  const naturalHeight = project?.video_height ?? clientDims?.height ?? FALLBACK_HEIGHT;
  const ratio = naturalWidth / naturalHeight;
  const displayWidth = Math.min(room.width, room.height * ratio);
  const displayHeight = displayWidth / ratio;

  // Drawn at the resolution it is shown at, whatever the video's own: the captions are vector, so a
  // low-resolution video still gets sharp ones, and layout is proportional to frame height, so this
  // is the export's picture at screen size.
  const dpr = typeof window === "undefined" ? 1 : window.devicePixelRatio;
  // In steps of 16 px: dragging a panel edge changes the size every pixel, and each new
  // size is a new scene to lay out. The canvas is scaled to fit, so a few pixels of
  // difference cost nothing visible.
  const sceneHeight = Math.max(
    2,
    Math.min(MAX_SCENE_HEIGHT, Math.ceil((displayHeight * dpr) / 16) * 16),
  );
  const scene = useMemo<SceneInput>(
    () => ({
      transcript: shown,
      style,
      width: Math.max(2, Math.round(sceneHeight * ratio)),
      height: sceneHeight,
      caption_offset_ms: captionOffsetMs,
    }),
    [shown, style, sceneHeight, ratio, captionOffsetMs],
  );

  if (!project) return null;

  const note = (body: ReactNode, testId?: string) => (
    <div
      data-testid={testId}
      className="max-w-md rounded-md border border-border bg-card p-6 text-sm text-muted-foreground"
    >
      {body}
    </div>
  );

  return (
    // The picture is the video's, not the page's: it is never mirrored.
    <div
      ref={container}
      dir="ltr"
      className="flex h-full min-h-0 w-full items-center justify-center"
    >
      {!project.video_storage_key ? (
        note(t("No video uploaded yet."))
      ) : shown.segments.length === 0 ? (
        note(t("Waiting for transcription to complete to show the preview…"))
      ) : previewBlocked ? (
        note(
          <>
            <p className="font-medium text-foreground">
              {t("This browser cannot preview this video.")}
            </p>
            <p className="mt-1">
              {t(
                "You can still download it from the toolbar above, the MP4 (H.264) download plays in every browser, or open any format in a desktop player like VLC.",
              )}
            </p>
          </>,
          "preview-unsupported",
        )
      ) : displayWidth > 0 ? (
        <div
          data-testid="caption-preview"
          className="relative shrink-0 overflow-hidden rounded-md border border-border bg-black"
          style={{ width: displayWidth, height: displayHeight }}
        >
          <video
            ref={attachVideo}
            src={videoSrc}
            loop
            playsInline
            preload="metadata"
            className="h-full w-full cursor-pointer"
            // A tap on the picture plays or pauses, as on a phone.
            onClick={(e) => {
              const v = e.currentTarget;
              if (v.paused) v.play().catch(() => undefined);
              else v.pause();
            }}
            onLoadedMetadata={(e) => {
              const v = e.currentTarget;
              if (v.videoWidth && v.videoHeight) {
                setClientDims({ width: v.videoWidth, height: v.videoHeight });
              }
            }}
            onError={() => setPreviewBlocked(true)}
          >
            <track kind="captions" />
          </video>
          {interactive && <SafeZones ratio={ratio} />}
          <CaptionCanvas
            video={video}
            scene={scene}
            displayWidth={displayWidth}
            displayHeight={displayHeight}
            interactive={interactive}
          />
        </div>
      ) : null}
    </div>
  );
}

/** Where Reels, TikTok and Shorts put their own buttons, shaded over a vertical video when asked. */
function SafeZones({ ratio }: { ratio: number }) {
  const shown = useSafeZones((s) => s.shown);
  if (!shown) return null;
  return zonesFor(ratio).map((z) => (
    <div
      key={z.name}
      data-testid="safe-zone"
      aria-hidden
      className="pointer-events-none absolute border border-white/40 bg-[repeating-linear-gradient(135deg,rgba(255,255,255,0.16)_0_6px,transparent_6px_14px)]"
      style={{
        left: `${z.x * 100}%`,
        top: `${z.y * 100}%`,
        width: `${z.w * 100}%`,
        height: `${z.h * 100}%`,
      }}
    />
  ));
}
