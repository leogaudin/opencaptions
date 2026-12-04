// /<page>.md: a page as the Markdown it is written in (docs/<page>.md, without its front matter).
// Its links to other pages are relative `.md` links, which resolve to these same copies.
import type { APIRoute, GetStaticPaths } from "astro";
import { getCollection } from "astro:content";

export const getStaticPaths = (async () =>
  (await getCollection("docs")).map((page) => ({
    params: { slug: page.id },
    props: { body: page.body ?? "" },
  }))) satisfies GetStaticPaths;

export const GET: APIRoute<{ body: string }> = ({ props }) =>
  new Response(props.body, { headers: { "Content-Type": "text/markdown; charset=utf-8" } });
