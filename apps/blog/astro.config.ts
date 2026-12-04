import mdx from "@astrojs/mdx";
import sitemap from "@astrojs/sitemap";
import { defineConfig } from "astro/config";

// The blog is a folder of opencaptions.app: the web Dockerfile builds it into the demo site at
// /blog/, so it shares the site's address, its engine (/engine/) and its Worker. The figures draw
// with that engine and read the engine's own test data and the app's presets from the repository,
// the same commit the engine was built from.
export default defineConfig({
  site: "https://opencaptions.app",
  base: "/blog",
  trailingSlash: "always",
  integrations: [mdx(), sitemap()],
  markdown: { shikiConfig: { theme: "github-dark-dimmed" } },
  vite: { server: { fs: { allow: [".."] } } },
});
