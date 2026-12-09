/**
 * Where the short-video apps put their own buttons over a vertical video (`safeZones.json`, which
 * the iPhone and Mac app read too), and whether the preview shows them: a choice kept in this
 * browser.
 */
import { create } from "zustand";
import data from "@/lib/safeZones.json";

export interface Zone {
  name: string;
  x: number;
  y: number;
  w: number;
  h: number;
}

/** The zones over a video of `width` / `height`: none for one that is not vertical. */
export function zonesFor(ratio: number): Zone[] {
  return ratio > 0 && ratio <= data.max_ratio ? data.zones : [];
}

const KEY = "showSafeZones";

function saved(): boolean {
  try {
    return localStorage.getItem(KEY) === "1";
  } catch {
    return false;
  }
}

export const useSafeZones = create<{ shown: boolean; toggle: () => void }>((set, get) => ({
  shown: saved(),
  toggle: () => {
    const shown = !get().shown;
    try {
      localStorage.setItem(KEY, shown ? "1" : "0");
    } catch {
      // Not remembered (a private window); it still toggles.
    }
    set({ shown });
  },
}));
