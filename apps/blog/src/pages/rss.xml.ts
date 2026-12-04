import rss from "@astrojs/rss";
import type { APIContext } from "astro";
import { BLOG, posts } from "../lib/posts";

export async function GET(context: APIContext) {
  return rss({
    title: BLOG.name,
    description: BLOG.summary,
    // The channel links to the blog; items name their own address from the site's root.
    site: new URL("/blog/", context.site ?? "https://opencaptions.app"),
    items: (await posts()).map((post) => ({
      title: post.data.title,
      description: post.data.description,
      pubDate: post.data.date,
      link: `/blog/${post.id}/`,
      categories: post.data.tags,
    })),
  });
}
