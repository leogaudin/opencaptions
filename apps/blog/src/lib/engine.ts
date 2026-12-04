/**
 * The caption engine for the figures: the WebAssembly the site serves at /engine/, built from the
 * same commit as this blog. The figures call its C functions directly, through the least that
 * makes them usable; the editor's own loader (apps/web/src/lib/engine.ts) does much more.
 *
 * Each `Engine` is an instance of its own with its own fonts, so a figure that must draw with the
 * engine's test fonts does not share a font book with one that draws with the site's.
 */

interface Exports {
  memory: WebAssembly.Memory;
  oc_alloc(len: number): number;
  oc_result_ptr(): number;
  oc_result_len(): number;
  oc_add_font(ptr: number, len: number): number;
  oc_scene_new(ptr: number, len: number): number;
  oc_scene_free(scene: number): void;
  oc_render(scene: number, t: number): number;
  oc_frame_ptr(scene: number): number;
  oc_frame_width(scene: number): number;
  oc_frame_height(scene: number): number;
}

const ENGINE = "/engine";
const encoder = new TextEncoder();
const decoder = new TextDecoder();

async function fetchOk(url: string): Promise<Response> {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return r;
}

export async function fetchBytes(url: string): Promise<Uint8Array> {
  return new Uint8Array(await (await fetchOk(url)).arrayBuffer());
}

let compiled: Promise<WebAssembly.Module> | undefined;

/** The module, compiled once for every figure on the page. */
function module(): Promise<WebAssembly.Module> {
  compiled ??= fetchOk(`${ENGINE}/opencaptions_engine.wasm`).then(async (r) => {
    try {
      return await WebAssembly.compileStreaming(r.clone());
    } catch {
      return WebAssembly.compile(await r.arrayBuffer());
    }
  });
  return compiled;
}

/** The site's bundled faces, in the order the server registers them (their file names). */
export async function siteFonts(): Promise<string[]> {
  const raw = (await (await fetchOk(`${ENGINE}/fonts.json`)).json()) as
    | string[]
    | { fonts: string[] };
  const files = Array.isArray(raw) ? raw : raw.fonts;
  return [...files].sort().map((f) => `${ENGINE}/fonts/${encodeURIComponent(f)}`);
}

export class Engine {
  private constructor(private readonly x: Exports) {}

  /** A new instance with `fonts` (addresses of font files) registered in order. */
  static async load(fonts: string[]): Promise<Engine> {
    const [mod, files] = await Promise.all([module(), Promise.all(fonts.map(fetchBytes))]);
    const instance = await WebAssembly.instantiate(mod, {});
    const engine = new Engine(instance.exports as unknown as Exports);
    files.forEach((bytes, i) => {
      if (!engine.x.oc_add_font(...engine.put(bytes))) {
        throw new Error(`the engine refused ${fonts[i]}`);
      }
    });
    return engine;
  }

  private put(bytes: Uint8Array): [number, number] {
    const ptr = this.x.oc_alloc(bytes.length);
    new Uint8Array(this.x.memory.buffer, ptr, bytes.length).set(bytes);
    return [ptr, bytes.length];
  }

  /** Lays out a scene: the same JSON the server and the app send (`SceneInput`). */
  scene(input: unknown): Scene {
    const handle = this.x.oc_scene_new(...this.put(encoder.encode(JSON.stringify(input))));
    if (!handle) {
      const why = decoder.decode(
        new Uint8Array(this.x.memory.buffer, this.x.oc_result_ptr(), this.x.oc_result_len()),
      );
      throw new Error(`the engine refused the scene: ${why}`);
    }
    return new Scene(this.x, handle);
  }
}

export class Scene {
  constructor(
    private readonly x: Exports,
    private handle: number,
  ) {}

  get width(): number {
    return this.x.oc_frame_width(this.handle);
  }

  get height(): number {
    return this.x.oc_frame_height(this.handle);
  }

  /** Brings the frame to `t` seconds; false when no pixel changed. */
  render(t: number): boolean {
    return this.x.oc_render(this.handle, t) === 1;
  }

  /** The whole frame as the engine holds it (straight-alpha RGBA), valid until the next call. */
  pixels(): Uint8Array {
    const size = this.width * this.height * 4;
    return new Uint8Array(this.x.memory.buffer, this.x.oc_frame_ptr(this.handle), size);
  }

  /** The frame copied out, to draw on a canvas. */
  image(): ImageData {
    return new ImageData(new Uint8ClampedArray(this.pixels()), this.width, this.height);
  }

  free(): void {
    if (this.handle) this.x.oc_scene_free(this.handle);
    this.handle = 0;
  }
}

/**
 * FNV-1a over 64 bits, kept in four 16-bit parts (a BigInt is far too slow over megabytes): the
 * fingerprint the engine's golden test takes of its frames. The same as
 * scripts/check-wasm-frames.mjs, which holds the WebAssembly build to it in CI.
 */
export type Fingerprint = [number, number, number, number];

export const FNV_START: Fingerprint = [0x2325, 0x8422, 0x9ce4, 0xcbf2];

export function fingerprint(data: Uint8Array, h: Fingerprint): Fingerprint {
  let [h0, h1, h2, h3] = h;
  for (let i = 0; i < data.length; i++) {
    h0 ^= data[i] as number;
    const t0 = h0 * 0x1b3;
    const t1 = h1 * 0x1b3 + (t0 >>> 16);
    const t2 = h2 * 0x1b3 + (t1 >>> 16) + (h0 << 8);
    const t3 = h3 * 0x1b3 + (t2 >>> 16) + (h1 << 8);
    h0 = t0 & 0xffff;
    h1 = t1 & 0xffff;
    h2 = t2 & 0xffff;
    h3 = t3 & 0xffff;
  }
  return [h0, h1, h2, h3];
}

export function hex([h0, h1, h2, h3]: Fingerprint): string {
  return [h3, h2, h1, h0].map((part) => part.toString(16).padStart(4, "0")).join("");
}

/** Runs `start` once `el` comes near the screen, so a figure's downloads wait for its reader. */
export function whenNear(el: Element, start: () => void): void {
  if (!("IntersectionObserver" in window)) return start();
  const io = new IntersectionObserver(
    (entries) => {
      if (entries.some((e) => e.isIntersecting)) {
        io.disconnect();
        start();
      }
    },
    { rootMargin: "400px" },
  );
  io.observe(el);
}
