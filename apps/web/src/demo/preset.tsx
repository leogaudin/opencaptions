/**
 * The page a shared preset's link opens (opencaptions.app/preset/#…): the style drawn on a sample
 * line by the caption engine, and the way into the app. The preset is all in the link, after the
 * "#", so the site never receives it.
 */
import { StrictMode, useEffect, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import {
  type CaptionRenderer,
  createCaptionRenderer,
  loadCaptionEditor,
  type SharedPreset,
} from "@/lib/engine";
import { languageReady, useT } from "@/lib/i18n";
import type { StyleConfig, Transcript } from "@/types";
import "../index.css";
import { serveStaticFiles } from "./sources";

const WIDTH = 1080;
const HEIGHT = 1080;
const SECONDS_PER_WORD = 0.42;
/** Large on a phone's screen. A preset's own size is not the style's: applying one keeps the video's. */
const FONT_SIZE = 165;
/** Drawn when the style's own font is not one of the site's files. */
const STAND_IN_FONT = "Inter";
/** Where a block aligned to an edge sits: its place is that edge, not its centre. */
const EDGE = { left: 0.08, right: 0.92, center: 0.5, justify: 0.5 } as const;

/** `line` said at an even pace, with a beat of silence before it starts again. */
function spoken(line: string): Transcript {
  // Chinese, Japanese and Thai write no spaces: their words are found as a reader finds them.
  const words = [...new Intl.Segmenter(undefined, { granularity: "word" }).segment(line)]
    .filter((s) => s.isWordLike)
    .map((s, i) => ({
      text: s.segment,
      start: i * SECONDS_PER_WORD,
      end: (i + 0.92) * SECONDS_PER_WORD,
      confidence: 1,
    }));
  const end = words.length * SECONDS_PER_WORD;
  return {
    schema_version: 1,
    language: document.documentElement.lang,
    language_detection: "manual",
    duration: end + 0.8,
    segments: [{ id: "s1", words, start: 0, end, text: line }],
  };
}

function Stage({ config, onStandIn }: { config: StyleConfig; onStandIn: () => void }) {
  const t = useT();
  const line = t("This is how your next video could look");
  const canvas = useRef<HTMLCanvasElement>(null);

  // biome-ignore lint/correctness/useExhaustiveDependencies: onStandIn only reports; it changes nothing drawn.
  useEffect(() => {
    const ctx = canvas.current?.getContext("2d");
    if (!ctx) return;
    let live = true;
    let frame = 0;
    let engine: CaptionRenderer | undefined;
    (async () => {
      engine = await createCaptionRenderer();
      let font = config.font;
      await engine.loadFont(font).catch(async () => {
        font = STAND_IN_FONT;
        await engine?.loadFont(font);
        onStandIn();
      });
      const transcript = spoken(line);
      const fallback_fonts = await engine.loadFallbackFonts(transcript).catch(() => []);
      if (!live) return;
      engine.setScene({
        transcript,
        style: {
          ...config,
          font,
          font_size: FONT_SIZE,
          position_x: EDGE[config.align ?? "center"],
          position_y: 0.5,
        },
        width: WIDTH,
        height: HEIGHT,
        caption_offset_ms: 0,
        fallback_fonts,
      });
      const draw = (at: number) => {
        const update = engine?.render(at);
        if (update) ctx.putImageData(update.image, 0, update.top);
      };
      if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
        draw(SECONDS_PER_WORD * 1.8);
        return;
      }
      const began = performance.now();
      const tick = (now: number) => {
        draw(((now - began) / 1000) % transcript.duration);
        frame = requestAnimationFrame(tick);
      };
      frame = requestAnimationFrame(tick);
    })().catch((e: unknown) => console.error("the preset could not be drawn", e));
    return () => {
      live = false;
      cancelAnimationFrame(frame);
      engine?.dispose();
    };
  }, [config, line]);

  return (
    <div className="overflow-hidden rounded-2xl bg-gradient-to-b from-[#3a4058] to-[#171a24]">
      <canvas ref={canvas} width={WIDTH} height={HEIGHT} className="block w-full" />
    </div>
  );
}

function PresetPage() {
  const t = useT();
  const [code, setCode] = useState(location.hash.slice(1));
  const [preset, setPreset] = useState<SharedPreset | null>(null);
  const [failed, setFailed] = useState(false);
  const [standIn, setStandIn] = useState(false);

  useEffect(() => {
    const changed = () => setCode(location.hash.slice(1));
    window.addEventListener("hashchange", changed);
    return () => window.removeEventListener("hashchange", changed);
  }, []);

  useEffect(() => {
    let live = true;
    setPreset(null);
    setFailed(false);
    setStandIn(false);
    loadCaptionEditor()
      .then((editor) => editor.openPresetLink(code))
      .then(
        (p) => live && setPreset(p),
        () => live && setFailed(true),
      );
    return () => {
      live = false;
    };
  }, [code]);

  return (
    <div className="mx-auto flex min-h-screen max-w-md flex-col px-4 pb-10">
      <header className="flex h-16 items-center">
        <a href="/" className="flex items-center gap-2 text-lg font-bold tracking-tight">
          <img src="/favicon.svg" alt="" width={28} height={28} className="h-7 w-7" />
          OpenCaptions
        </a>
      </header>
      <main>
        {failed ? (
          <p className="py-16 text-center text-muted-foreground" role="alert">
            {t("This link holds no preset, or part of it is missing. Ask for it again.")}
          </p>
        ) : (
          <>
            {preset ? (
              <Stage config={preset.config} onStandIn={() => setStandIn(true)} />
            ) : (
              <div className="aspect-square rounded-2xl bg-muted" />
            )}
            <p className="mt-5 text-sm text-muted-foreground">
              {t("A caption style shared with you")}
            </p>
            <h1
              className="mt-1 min-h-9 break-words text-3xl font-extrabold tracking-tight"
              data-testid="preset-name"
            >
              {preset?.name}
            </h1>
            <p className="mt-2 text-muted-foreground">
              {t("Open it in the app to keep it, then use it on any video.")}
              {standIn &&
                ` ${t("Its font, {font}, shows in the app.", { font: preset?.config.font ?? "" })}`}
            </p>
          </>
        )}
        <div className="mt-6 flex flex-col gap-3">
          {!failed && (
            <a
              href={`opencaptions://preset#${code}`}
              data-testid="open-in-app"
              className="rounded-xl bg-primary px-5 py-3.5 text-center font-bold text-primary-foreground hover:bg-primary/90"
            >
              {t("Open in OpenCaptions")}
            </a>
          )}
          <a
            href="/app/preset"
            className="rounded-xl border border-border px-5 py-3.5 text-center font-bold hover:bg-accent"
          >
            {t("Get the app")}
          </a>
        </div>
      </main>
    </div>
  );
}

serveStaticFiles();
const rootElement = document.getElementById("root");
if (!rootElement) throw new Error("Root element #root not found");
languageReady.then(() => {
  createRoot(rootElement).render(
    <StrictMode>
      <PresetPage />
    </StrictMode>,
  );
});
