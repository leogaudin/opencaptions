/**
 * The presets saved without a server: a JSON file in the user's configuration folder, not the cache,
 * which may be emptied at any time.
 */
import { randomUUID } from "node:crypto";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { OpenCaptionsError, type StyleConfig } from "../client.ts";
import { type Look, presetName, savedPreset } from "../looks.ts";

function file(): string {
  const base = process.env.XDG_CONFIG_HOME || join(homedir(), ".config");
  return join(base, "opencaptions", "presets.json");
}

export async function savedPresets(): Promise<Look[]> {
  let text: string;
  try {
    text = await readFile(file(), "utf8");
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return [];
    throw error;
  }
  try {
    return JSON.parse(text) as Look[];
  } catch {
    throw new OpenCaptionsError(`The saved presets cannot be read: ${file()} is not JSON.`);
  }
}

async function write(presets: Look[]): Promise<void> {
  await mkdir(dirname(file()), { recursive: true });
  const next = `${file()}.tmp`;
  await writeFile(next, JSON.stringify(presets, null, 2));
  await rename(next, file());
}

export async function savePreset(name: string, config: StyleConfig): Promise<Look> {
  const saved = await savedPresets();
  const look = { id: `saved:${randomUUID()}`, name: presetName(name, saved), config };
  await write([look, ...saved]);
  return look;
}

export async function deletePreset(name: string): Promise<void> {
  const saved = await savedPresets();
  const { id } = savedPreset(name, saved);
  await write(saved.filter((l) => l.id !== id));
}
