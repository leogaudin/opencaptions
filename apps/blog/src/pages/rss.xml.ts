import rss from "@astrojs/rss";
import type { APIContext } from "astro";
import { getCollection } from "astro:content";

export async function GET(context: APIContext) {
  const posts = (await getCollection("posts")).sort((a, b) => b.data.date.valueOf() - a.data.date.valueOf());
  return rss({
    title: "OpenCaptions blog",
    description: "Notes from building OpenCaptions: how the captions are drawn, and what broke on the way.",
    // The channel links to the blog; items name their own address from the site's root.
    site: new URL("/blog/", context.site ?? "https://opencaptions.app"),
    items: posts.map((post) => ({
      title: post.data.title,
      description: post.data.description,
      pubDate: post.data.date,
      link: `/blog/${post.id}/`,
    })),
  });
}
