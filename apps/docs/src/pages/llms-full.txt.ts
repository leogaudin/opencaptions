// /llms-full.txt: every page of the documentation in one Markdown file, in the sidebar's order,
// each under its address (see src/lib/pages.ts).
import type { APIRoute } from "astro";
import { absolute, htmlUrl, sections } from "../lib/pages";

export const GET: APIRoute = async () => {
  const pages = (await sections()).flatMap(([, list]) => list);
  const text = pages.map((page) => `<!-- ${htmlUrl(page.id)} -->\n\n${absolute(page).trim()}\n`).join("\n---\n\n");
  return new Response(text, { headers: { "Content-Type": "text/plain; charset=utf-8" } });
};
