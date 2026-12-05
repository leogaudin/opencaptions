// /og/<page>.png: a page's link card, for a chat, a feed or a search result (og:image, set in
// src/routeData.ts). lib/card.ts is the blog's, copied in by the Dockerfile.
import type { APIRoute, GetStaticPaths } from "astro";
import { getCollection } from "astro:content";
import { card } from "../../lib/card";
import { htmlUrl } from "../../lib/pages";

export const getStaticPaths = (async () =>
  (await getCollection("docs")).map((page) => ({
    params: { slug: page.id },
    props: { title: page.data.title, description: page.data.description, id: page.id },
  }))) satisfies GetStaticPaths;

export const GET: APIRoute<{ title: string; description?: string; id: string }> = async ({ props }) => {
  const png = await card({
    title: props.title,
    subtitle: props.description,
    footer: htmlUrl(props.id).replace("https://", ""),
    section: "Docs",
  });
  return new Response(png, { headers: { "Content-Type": "image/png" } });
};
