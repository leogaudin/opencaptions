// /blog/og.png: the blog's own card for link previews (see lib/card.ts).
import type { APIRoute } from "astro";
import { card } from "../lib/card";
import { BLOG } from "../lib/posts";

export const GET: APIRoute = async () => {
  const png = await card({ title: BLOG.title, subtitle: BLOG.description, footer: "opencaptions.app/blog" });
  return new Response(png, { headers: { "Content-Type": "image/png" } });
};
