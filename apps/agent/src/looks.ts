/**
 * The built-in looks (the same file the web and the iPhone app read, copied by
 * scripts/generate-api-types.sh) and the style settings, described from the API's own schema.
 */
import type { StyleConfig } from "./client.ts";
import { OpenCaptionsError } from "./client.ts";
import presets from "./generated/presets.json" with { type: "json" };
import schemas from "./generated/schemas.json" with { type: "json" };

export interface Look {
  id: string;
  name: string;
  config: StyleConfig;
}

export const LOOKS = presets as Look[];

function match(looks: Look[], name: string): Look | undefined {
  const wanted = name.trim().toLowerCase();
  return looks.find(
    (l) => l.name.toLowerCase() === wanted || l.id === wanted || l.id === `builtin:${wanted}`,
  );
}

/**
 * A look by its name or id, in any case: "Bold", "bold" and "builtin:bold" are the same. The
 * built-in looks come first, then the user's saved presets.
 */
export function findLook(name: string, saved: Look[] = []): Look {
  const look = match(LOOKS, name) ?? match(saved, name);
  if (!look) {
    const names = [...LOOKS, ...saved].map((l) => l.name).join(", ");
    throw new OpenCaptionsError(`There is no look called "${name}". The looks: ${names}.`);
  }
  return look;
}

/** The saved presets `look` may mean: none are read when it is a built-in look, or no look. */
export async function savedFor(
  look: string | undefined,
  load: () => Promise<Look[]>,
): Promise<Look[]> {
  return look === undefined || match(LOOKS, look) ? [] : load();
}

/** The name a new preset may take: not empty, and not one a look or preset already has. */
export function presetName(name: string, saved: Look[]): string {
  const trimmed = name.trim().slice(0, 60);
  if (!trimmed) throw new OpenCaptionsError("A preset needs a name.");
  if (match(LOOKS, trimmed) || match(saved, trimmed)) {
    throw new OpenCaptionsError(`There is already a look called "${trimmed}".`);
  }
  return trimmed;
}

/** The saved preset called `name`; a built-in look is not one, and cannot be deleted. */
export function savedPreset(name: string, saved: Look[]): Look {
  const look = match(saved, name);
  if (!look) throw new OpenCaptionsError(`There is no saved preset called "${name}".`);
  return look;
}

/** The built-in looks, then the user's saved presets under their own heading. */
export function describeLooks(saved: Look[]): string {
  const lines = LOOKS.map(describeLook);
  if (saved.length > 0) lines.push("", "Your saved presets:", ...saved.map(describeLook));
  return lines.join("\n");
}

/** One line on a look: its name, then what makes it what it is. */
export function describeLook(look: Look): string {
  const c = look.config;
  const parts = [c.animation, c.font, ...(c.text_case === "upper" ? ["capitals"] : [])];
  if (c.background && c.background !== "none") parts.push(`${c.background} background`);
  if (c.blend && c.blend !== "normal") parts.push(`${c.blend} blend`);
  parts.push(`highlight ${(c.highlight_colors ?? []).join(" ")}`);
  return `${look.name}: ${parts.join(", ")}`;
}

interface Property {
  type?: string;
  enum?: unknown[];
  anyOf?: Property[];
  items?: Property;
  minimum?: number;
  maximum?: number;
  maxItems?: number;
  pattern?: string;
  default?: unknown;
  description?: string;
}

/** The style's JSON schema, every setting optional: what a tool takes as changes to a look. */
export const STYLE_SCHEMA = (() => {
  const { required: _required, ...schema } = schemas.style as { required?: string[] };
  return schema;
})();

/** The save options' JSON schema (format, size, frame rate, captions only). */
export const SAVE_SCHEMA = schemas.save as { properties: Record<string, Property> };

/** Every style setting with its type, range and meaning, one per line. */
export function describeStyle(): string {
  const properties = (schemas.style as { properties: Record<string, Property> }).properties;
  return Object.entries(properties)
    .map(
      ([name, p]) => `${name} (${kind(p)}, default ${JSON.stringify(p.default)}): ${p.description}`,
    )
    .join("\n");
}

function kind(p: Property): string {
  if (p.enum) return `one of ${p.enum.join(", ")}`;
  if (p.type === "array") {
    if (p.items?.pattern) return `up to ${p.maxItems} colours #RRGGBB`;
    return `up to ${p.maxItems} word looks`;
  }
  if (p.pattern)
    return p.pattern.includes("{2}") ? "colour #RRGGBB or #RRGGBBAA" : "colour #RRGGBB";
  if (p.minimum !== undefined) return `${p.type} ${p.minimum} to ${p.maximum}`;
  return p.type ?? "value";
}
