// /blog/llms.txt: the posts for agents, each as plain Markdown (see markdown() in lib/posts.ts).
// The site's own llms.txt points here, so a new post needs no edit there.
import type { APIRoute } from "astro";
import { BLOG, day, posts } from "../lib/posts";

export const GET: APIRoute = async () => {
  const lines = [
    `# ${BLOG.name}`,
    "",
    `> ${BLOG.summary}`,
    "",
    "Each link is a post as plain Markdown; its web page, with the live figures, is the same address without `.md` and with a final slash.",
    "",
    "## Posts",
    "",
  ];
  for (const { id, data } of await posts()) {
    const link = `https://opencaptions.app/blog/${id}.md`;
    lines.push(`- [${data.title}](${link}): ${data.description} (${day(data.date)})`);
  }
  lines.push(
    "",
    "## Elsewhere",
    "",
    "- [RSS feed](https://opencaptions.app/blog/rss.xml)",
    "- [OpenCaptions](https://opencaptions.app/llms.txt): the site, the app and the documentation",
    "",
  );
  return new Response(lines.join("\n"), { headers: { "Content-Type": "text/plain; charset=utf-8" } });
};
