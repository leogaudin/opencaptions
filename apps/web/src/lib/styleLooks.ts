/**
 * The choices of the style panel's Background, Animation and Blend tabs, and how each is applied.
 * The iOS app's counterpart is `StyleConfig.withBackground` in OpenCaptionsKit.
 */
import { msg } from "@/lib/i18n";
import type { Animation, CaptionBackground, StyleConfig } from "@/types";

export const BACKGROUNDS: readonly CaptionBackground[] = ["none", "solid", "pill", "square"];

export const BACKGROUND_NAMES: Record<CaptionBackground, string> = {
  none: msg("None"),
  solid: msg("Solid"),
  pill: msg("Pill"),
  square: msg("Square"),
};

export const ANIMATION_NAMES: Record<Animation, string> = {
  word_highlight: msg("Highlight"),
  highlight_box: msg("Box"),
  word_pop: msg("Pop"),
  word_fade: msg("Fade"),
  word_sweep: msg("Karaoke"),
  word_underline: msg("Underline"),
  typewriter: msg("Typewriter"),
  none: msg("None"),
  word_bounce: msg("Bounce"),
  lyric_focus: msg("Focus"),
  highlight_slide: msg("Slide"),
  line_bar: msg("Progress"),
  stickers: msg("Stickers"),
  word_press: msg("Press"),
  letter_rise: msg("Rise"),
  word_slam: msg("Slam"),
  drift: msg("Drift"),
  blur_in: msg("Blur In"),
  glint: msg("Glint"),
  weight: msg("Weight"),
  saber: msg("Saber"),
  signal: msg("Signal"),
  trailer: msg("Trailer"),
  marker: msg("Marker"),
  decode: msg("Decode"),
  rays: msg("Rays"),
  echo: msg("Echo"),
  reveal: msg("Reveal"),
  depth: msg("Depth"),
  liquid: msg("Liquid"),
  elastic: msg("Elastic"),
  split: msg("Split"),
  block: msg("Block"),
  beat: msg("Beat"),
  flap: msg("Flap"),
  count: msg("Count"),
  scroll: msg("Scroll"),
  reel: msg("Reel"),
  fill: msg("Fill"),
  snap: msg("Snap"),
  pulse: msg("Pulse"),
  knockout: msg("Knockout"),
  mirror: msg("Mirror"),
  fold: msg("Fold"),
  embers: msg("Embers"),
  shatter: msg("Shatter"),
  spray: msg("Spray"),
  resolve: msg("Resolve"),
  morph: msg("Morph"),
  ripple: msg("Ripple"),
  neon: msg("Neon"),
  spotlight: msg("Spotlight"),
};

/** Every animation, in the order the style panel shows them: the order of the names above. */
export const ANIMATIONS = Object.keys(ANIMATION_NAMES) as Animation[];

/** How many highlight colours a style holds, the API's limit. */
export const MAX_HIGHLIGHT_COLORS = 4;

export const CASES: readonly StyleConfig["text_case"][] = ["none", "upper"];
export const CASE_NAMES: Record<StyleConfig["text_case"], string> = {
  none: msg("Normal"),
  upper: msg("Uppercase"),
};

export type Blend = StyleConfig["blend"];

/** The blends, named and ordered as Photoshop's layer blend modes are. */
export const BLEND_NAMES: Record<Blend, string> = {
  normal: msg("Normal"),
  darken: msg("Darken"),
  multiply: msg("Multiply"),
  lighten: msg("Lighten"),
  screen: msg("Screen"),
  color_dodge: msg("Color Dodge"),
  overlay: msg("Overlay"),
  hard_light: msg("Hard Light"),
  difference: msg("Difference"),
  exclusion: msg("Exclusion"),
};

export const BLENDS = Object.keys(BLEND_NAMES) as Blend[];

type Kebab<S extends string> = S extends `${infer A}_${infer B}` ? `${A}-${Kebab<B>}` : S;

/** A blend as CSS's `mix-blend-mode` names it: the same W3C mode, in kebab case. */
export function cssBlend(blend: Blend): Kebab<Blend> {
  return blend.replaceAll("_", "-") as Kebab<Blend>;
}

/** A background with no opacity would show nothing, so choosing one gives it a visible opacity. */
export const VISIBLE_BACKGROUND_OPACITY = 0.7;

export function withBackground(style: StyleConfig, background: CaptionBackground): StyleConfig {
  const opacity =
    background !== "none" && style.background_opacity < 0.05
      ? VISIBLE_BACKGROUND_OPACITY
      : style.background_opacity;
  return { ...style, background, background_opacity: opacity };
}
