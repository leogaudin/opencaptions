import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defaultClientConditions, defineConfig, type Plugin } from "vite";
import { fillPage, localizePage, renderDemo } from "./scripts/demo-prerender.ts";
import { PAGE_LANGUAGES, safeZonePage } from "./scripts/safe-zone-page.ts";

// The public demo (opencaptions.app), a second entry of this app with no API: static files for
// a Cloudflare Worker. `demo-public/` replaces `public/` so the application's own assets stay out.
// The application's own index.html sits in the same folder, and the dev server would serve it at
// "/": the app, with no API behind it. The demo is demo.html.
// A page's address names its language: "/" is English, "/fr/" French, and so on.
const LANGUAGE_PATH = /^\/([a-z]{2})\/(\?.*)?$/;
const SAFE_ZONES_PATH = /^\/safe-zones(?:\/([a-z]{2}))?\/?(\?.*)?$/;

const demoAsIndex: Plugin = {
  name: "demo-as-index",
  configureServer(server) {
    server.middlewares.use((req, _res, next) => {
      if (req.url === "/" || req.url?.startsWith("/?") || LANGUAGE_PATH.test(req.url ?? "")) {
        req.url = "/demo.html";
      } else if (/^\/preset\/?(\?.*)?$/.test(req.url ?? "")) {
        req.url = "/preset.html";
      } else if (SAFE_ZONES_PATH.test(req.url ?? "")) {
        req.url = "/safe-zones.html";
      }
      next();
    });
  },
};

// The page's <head> (title, cards, structured data) and its text are written into the HTML, so a
// crawler that runs no script reads them; React replaces the body when the demo is ready. The
// build also writes the page of every other language, at "/<code>/index.html".
let outDir = "";
const demoPage: Plugin = {
  name: "demo-page",
  configResolved(config) {
    outDir = config.command === "build" ? path.resolve(config.root, config.build.outDir) : "";
  },
  async transformIndexHtml(html, ctx) {
    // A shared preset's page is the visitor's own: there is nothing in it for a crawler to read.
    if (ctx.path === "/preset.html") return html;
    if (ctx.path === "/safe-zones.html") {
      // The build fills it in once its script has a name, one page a language (closeBundle).
      if (!ctx.server) return html;
      return safeZonePage(html, SAFE_ZONES_PATH.exec(ctx.originalUrl ?? "")?.[1] ?? "en");
    }
    const code = LANGUAGE_PATH.exec(ctx.originalUrl ?? "")?.[1] ?? "en";
    const pages = await renderDemo({ only: code, server: ctx.server });
    const page = pages[code] ?? (pages.en as NonNullable<(typeof pages)[string]>);
    // In dev the styles arrive with the script, so only the head is filled in (no unstyled body).
    return fillPage(html, page, pages[code] ? code : "en", !ctx.server);
  },
  async closeBundle() {
    if (!outDir) return;
    const built = readFileSync(path.join(outDir, "demo.html"), "utf8");
    const pages = await renderDemo();
    const english = pages.en;
    if (!english) throw new Error("no English page was prerendered");
    // A page has a folder of its own, so its address has no ".html".
    const pageAt = (folder: string, html: string) => {
      mkdirSync(path.join(outDir, folder), { recursive: true });
      writeFileSync(path.join(outDir, folder, "index.html"), html);
    };
    const take = (name: string) => {
      const file = path.join(outDir, `${name}.html`);
      const html = readFileSync(file, "utf8");
      rmSync(file);
      return html;
    };
    pageAt("preset", take("preset"));
    const safeZones = take("safe-zones");
    for (const code of PAGE_LANGUAGES) {
      pageAt(code === "en" ? "safe-zones" : `safe-zones/${code}`, safeZonePage(safeZones, code));
    }
    for (const [code, page] of Object.entries(pages)) {
      if (code !== "en") pageAt(code, localizePage(built, english, page, code));
    }
  },
};

export default defineConfig({
  root: import.meta.dirname,
  publicDir: "demo-public",
  plugins: [demoAsIndex, demoPage, react(), tailwindcss()],
  resolve: {
    alias: { "@": path.resolve(import.meta.dirname, "./src") },
    // The speech model's runtime (src/demo/transcribe.worker.ts) comes from its CDN when a visitor asks
    // for it: its file is over the 25 MiB Cloudflare takes.
    conditions: ["onnxruntime-web-use-extern-wasm", ...defaultClientConditions],
  },
  server: { host: true, port: 5174 },
  build: {
    outDir: "dist-demo",
    sourcemap: false,
    rollupOptions: {
      input: ["demo.html", "preset.html", "safe-zones.html"].map((f) =>
        path.resolve(import.meta.dirname, f),
      ),
    },
  },
});
