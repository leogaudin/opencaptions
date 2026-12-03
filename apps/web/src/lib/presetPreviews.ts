/**
 * What each preset looks like, drawn by the engine: the code that draws the preview and the
 * export, so a tile cannot disagree with the result, in the preset's own font, colours and
 * highlight. The engine draws the iOS app's tiles too, so both show the same one.
 */
import { useEffect, useState } from "react";
import { type CaptionRenderer, createCaptionRenderer } from "@/lib/engine";
import type { BuiltinPreset } from "@/lib/presets";
import type { StyleConfig } from "@/types";

/**
 * The plain card a tile sits on, the same dark in light and dark mode: captions are mostly white,
 * so they need a dark ground to be seen in both. (Paper, which has dark text, brings its own pill;
 * a look that blends is drawn over the card and a light half, by the engine.)
 */
export const TILE_CARD = "#232736";

let shared: Promise<CaptionRenderer> | null = null;

/** One engine for every tile. */
function renderer(): Promise<CaptionRenderer> {
  shared ??= createCaptionRenderer();
  shared.catch(() => {
    shared = null;
  });
  return shared;
}

/** A look to draw a tile of, by the id its tile is known by. */
export interface Look {
  id: string;
  config: StyleConfig;
  /** The letters in the sample colours, as a blend's tile has them. */
  sample?: boolean;
}

/** Tiles for any looks, by id, as image URLs. */
export async function drawLooks(looks: readonly Look[]): Promise<Record<string, string>> {
  const engine = await renderer();
  await Promise.all([...new Set(looks.map((l) => l.config.font))].map((f) => engine.loadFont(f)));
  const canvas = document.createElement("canvas");
  const ctx = canvas.getContext("2d");
  const out: Record<string, string> = {};
  if (!ctx) return out;
  for (const look of looks) {
    const tile = engine.tile(look.config, look.sample);
    canvas.width = tile.width;
    canvas.height = tile.height;
    ctx.putImageData(tile, 0, 0);
    out[look.id] = canvas.toDataURL("image/png");
  }
  return out;
}

let cached: Promise<Record<string, string>> | null = null;

/** The tiles, drawn once per page load. A failure is not remembered, so the next ask tries again. */
export function presetPreviews(presets: readonly BuiltinPreset[]): Promise<Record<string, string>> {
  cached ??= drawLooks(presets.map((p) => ({ id: p.id, config: p.config })));
  cached.catch(() => {
    cached = null;
  });
  return cached;
}

/** The tiles by preset id, or null until drawn (or if the engine could not be loaded). */
export function usePresetPreviews(
  presets: readonly BuiltinPreset[],
): Record<string, string> | null {
  const [previews, setPreviews] = useState<Record<string, string> | null>(null);
  useEffect(() => {
    let live = true;
    presetPreviews(presets).then(
      (p) => live && setPreviews(p),
      (e: unknown) => console.error("preset previews failed", e),
    );
    return () => {
      live = false;
    };
  }, [presets]);
  return previews;
}

/**
 * Tiles for looks that change as the style does (the choices of one setting, each in the
 * caption's current look). `key` names what the looks depend on, so they are drawn again only
 * when it changes. Null until drawn.
 */
export function useLookPreviews(
  looks: readonly Look[],
  key: string,
): Record<string, string> | null {
  const [previews, setPreviews] = useState<Record<string, string> | null>(null);
  // biome-ignore lint/correctness/useExhaustiveDependencies: `key` stands for the looks
  useEffect(() => {
    let live = true;
    drawLooks(looks).then(
      (tiles) => live && setPreviews(tiles),
      (e: unknown) => console.error("style previews failed", e),
    );
    return () => {
      live = false;
    };
  }, [key]);
  // The tiles of the last look stay until the new ones are drawn, so they do not blink.
  return previews;
}
