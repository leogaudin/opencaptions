// /blog/<post>/og.png: the post's card for link previews (see lib/card.ts).
import type { APIRoute, GetStaticPaths } from "astro";
import { card } from "../../lib/card";
import { day, minutes, type Post, posts } from "../../lib/posts";

export const getStaticPaths = (async () =>
  (await posts()).map((post) => ({ params: { slug: post.id }, props: { post } }))) satisfies GetStaticPaths;

export const GET: APIRoute<{ post: Post }> = async ({ props: { post } }) => {
  const { title, author, date } = post.data;
  const png = await card({ title, footer: `${author} · ${day(date)} · ${minutes(post)} min read` });
  return new Response(png, { headers: { "Content-Type": "image/png" } });
};
