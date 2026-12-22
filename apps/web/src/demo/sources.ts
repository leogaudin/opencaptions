import { setSources } from "@/lib/sources";

/** The public site has no API: its clips and its fonts are static files. */
export function serveStaticFiles(): void {
  setSources({
    video: (id) => `/demo/clips/${id}.mp4`,
    font: (family) => `/demo/fonts/${family.replace(/[^A-Za-z0-9]+/g, "-")}.ttf`,
  });
}
