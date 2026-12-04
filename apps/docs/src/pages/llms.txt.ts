// /llms.txt: what the documentation is and where each page's Markdown is (see src/lib/pages.ts).
import type { APIRoute } from "astro";
import { markdownUrl, SITE, sections } from "../lib/pages";

const SUMMARY =
  "OpenCaptions is free, open-source software (AGPL-3.0) that adds animated, word-by-word captions to videos. It transcribes speech with a model you choose (Whisper, Parakeet or Apple Speech), on an iPhone, iPad or Mac, on your computer from an agent or the command line, or on your own server with Docker, lets you style and correct every caption, and exports a captioned video or subtitle files. These are its docs.";

export const GET: APIRoute = async () => {
  const lines = [
    "# OpenCaptions documentation",
    "",
    `> ${SUMMARY}`,
    "",
    `Each link below is a page as plain Markdown; the same address without \`.md\` and with a final slash is its web page. All of the pages in one file: ${SITE}/llms-full.txt`,
  ];
  for (const [heading, pages] of await sections()) {
    lines.push("", `## ${heading}`, "");
    for (const page of pages) {
      const about = page.data.description ? `: ${page.data.description}` : "";
      lines.push(`- [${page.data.title}](${markdownUrl(page.id)})${about}`);
    }
  }
  lines.push(
    "",
    "## Elsewhere",
    "",
    "- [OpenCaptions](https://opencaptions.app/llms.txt): the site, the app and the blog",
    "- [GitHub repository](https://github.com/leogaudin/opencaptions)",
    "",
  );
  return new Response(lines.join("\n"), { headers: { "Content-Type": "text/plain; charset=utf-8" } });
};
