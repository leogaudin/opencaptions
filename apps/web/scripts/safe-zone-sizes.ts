/** The sizes the safe zone page states, from the zones the editors draw, for a 1080 × 1920 video. */
import { readFileSync } from "node:fs";

interface Zones {
  caption_y: number;
  zones: { name: string; x: number; y: number; w: number; h: number }[];
}

const data = JSON.parse(
  readFileSync(new URL("../src/lib/safeZones.json", import.meta.url), "utf8"),
) as Zones;

/** `html` with each `%name%` replaced by its size in pixels. */
export function fillSizes(html: string): string {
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
