/**
 * The safe zone page (`safe-zones.html`) in each language it is written in: `{{English text}}` becomes the
 * language's own (`src/demo/safe-zones.locales.json`), and `%name%` the sizes, from the zones the editors
 * draw, for a 1080 × 1920 video, or the page's own address and links.
 */
import { readFileSync } from "node:fs";

interface Zones {
  caption_y: number;
  zones: { name: string; x: number; y: number; w: number; h: number }[];
}

const data = JSON.parse(
  readFileSync(new URL("../src/lib/safeZones.json", import.meta.url), "utf8"),
) as Zones;

/** `html` with each `%name%` replaced by its size in pixels. */
function fillSizes(html: string): string {
  const zone = (name: string) => {
    const found = data.zones.find((z) => z.name === name);
    if (!found) throw new Error(`safeZones.json has no ${name} zone`);
    return found;
  };
  const sizes: Record<string, number> = {
    top: zone("top").h * 1920,
    bottom: zone("bottom").h * 1920,
    right: zone("buttons").w * 1080,
    rightFrom: zone("buttons").y * 1920,
    caption: data.caption_y * 1920,
  };
  // Rounded up to ten: a margin to remember, never less than what is covered.
  return html.replace(/%(top|bottom|right|rightFrom|caption)%/g, (_, name: string) =>
    String(
      name === "rightFrom"
        ? Math.floor((sizes[name] ?? 0) / 10) * 10
        : Math.ceil((sizes[name] ?? 0) / 10) * 10,
    ),
  );
}

const SITE = "https://opencaptions.app";
const texts = JSON.parse(
  readFileSync(new URL("../src/demo/safe-zones.locales.json", import.meta.url), "utf8"),
) as Record<string, Record<string, string>>;

/** The languages the page is written in, English first. */
export const PAGE_LANGUAGES = ["en", ...Object.keys(texts)];

const pagePath = (code: string) => (code === "en" ? "/safe-zones/" : `/safe-zones/${code}/`);

/** The page in the language `code`. Throws on a text that language does not have. */
export function safeZonePage(html: string, code: string): string {
  const own = code === "en" ? undefined : texts[code];
  if (code !== "en" && !own) throw new Error(`the safe zone page is not written in ${code}`);
  /** A language by its own name: "Español". */
  const nameOf = (c: string) => {
    const name = new Intl.DisplayNames([c], { type: "language" }).of(c) ?? c;
    return name.charAt(0).toLocaleUpperCase(c) + name.slice(1);
  };
  const links: Record<string, string> = {
    lang: code,
    url: SITE + pagePath(code),
    home: code === "en" ? "/" : `/${code}/`,
    alternates: [
      ...PAGE_LANGUAGES.map((c) => [c, c] as const),
      ["x-default", "en"] as const,
    ]
      .map(([tag, c]) => `<link rel="alternate" hreflang="${tag}" href="${SITE}${pagePath(c)}" />`)
      .join("\n"),
    languages: `<p class="note">${PAGE_LANGUAGES.filter((c) => c !== code)
      .map((c) => `<a href="${pagePath(c)}" hreflang="${c}" lang="${c}">${nameOf(c)}</a>`)
      .join(" · ")}</p>`,
    // Inside a script element: a "<" would end it.
    texts: JSON.stringify(own ?? {}).replaceAll("<", "\\u003c"),
  };
  const page = html
    .replace(/\{\{([\s\S]+?)\}\}/g, (_, english: string) => {
      const key = english.replace(/\s+/g, " ");
      if (!own) return key;
      const text = own[key];
      if (!text) throw new Error(`safe-zones.locales.json has no ${code} for "${key}"`);
      return text;
    })
    .replace(/%(lang|url|home|alternates|languages|texts)%/g, (_, name: string) => links[name] ?? "");
  return fillSizes(page);
}
