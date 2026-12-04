// What the pages, the feed, the cards and the Markdown copies all say about a post.
import { type CollectionEntry, getCollection } from "astro:content";
import { FIGURES } from "./figures";

export type Post = CollectionEntry<"posts">;

/** The blog itself, as its list, its feed and its card name it. */
export const BLOG = {
  name: "OpenCaptions blog",
  /** The card's two lines, and together the blog's one-line summary. */
  title: "Notes from building OpenCaptions",
  description: "How the captions are drawn, and what broke on the way.",
  summary: "Notes from building OpenCaptions: how the captions are drawn, and what broke on the way.",
};

/** Every post, newest first; the drafts too only when the build sets BLOG_DRAFTS=1. */
export async function posts(): Promise<Post[]> {
  const drafts = process.env.BLOG_DRAFTS === "1";
  return (await getCollection("posts", (post) => drafts || !post.data.draft)).sort(
    (a, b) => b.data.date.valueOf() - a.data.date.valueOf(),
  );
}

export const isoDay = (d: Date): string => d.toISOString().slice(0, 10);

export const day = (d: Date): string =>
  d.toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });

/**
 * The post as plain Markdown, for agents and readers that want the text without the page: the
 * MDX imports dropped, and each figure replaced by what it shows, in words.
 */
export function markdown(post: Post): string {
  const body = (post.body ?? "")
    .replace(/^import .*\n/gm, "")
    .replace(/<p class="lede">([\s\S]*?)<\/p>/g, "$1")
    .replace(/<(\w+)\b([^>]*?)\/>/g, (_, name: string, attrs: string) => figure(post, name, attrs))
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  const { title, description, author, date } = post.data;
  return `# ${title}\n\n${description}\n\n${author}, ${day(date)}. On the web, with its live figures: https://opencaptions.app/blog/${post.id}/\n\n${body}\n`;
}

type Cell = string | number | boolean | null;

/** A prop of a figure in the MDX given as a JSON array, such as a chart's `rows`. */
function arrayProp(attrs: string, name: string): Cell[][] | undefined {
  const found = new RegExp(`\\b${name}=\\{(\\[[\\s\\S]*?\\])\\}`).exec(attrs);
  return found ? JSON.parse(found[1].replace(/,(\s*\])/g, "$1")) : undefined;
}

/**
 * A figure in words: its caption, and a chart's numbers (a table for a DotChart's series, a list
 * for a BarChart's bars), so the Markdown copy keeps what the chart shows.
 */
function figure(post: Post, name: string, attrs: string): string {
  const caption = /caption="([^"]*)"/.exec(attrs)?.[1] ?? FIGURES[name];
  if (caption === undefined) throw new Error(`${post.id}: no words for the figure <${name} />`);
  const out = [`*[Figure on the web page: ${caption}]*`];
  const rows = arrayProp(attrs, "rows");
  if (rows) {
    const unit = /unit="([^"]*)"/.exec(attrs)?.[1] ?? "";
    const cell = (v: Cell) => (v === null ? "" : `${v}${unit}`);
    const series = arrayProp(attrs, "series");
    const total = /\btotal=\{(\[[^\]]*\])\}/.exec(attrs)?.[1];
    const all = total ? [...rows, JSON.parse(total) as Cell[]] : rows;
    if (series) {
      out.push(
        "",
        `| | ${series.map(([s]) => s).join(" | ")} |`,
        `|---|${series.map(() => "---|").join("")}`,
        ...all.map(([label, ...values]) => `| ${label} | ${values.map(cell).join(" | ")} |`),
      );
    } else {
      const marked = /legend=\{\["([^"]*)"/.exec(attrs)?.[1];
      out.push("", ...all.map(([label, v, on]) => `- ${label}: ${cell(v)}${on && marked ? ` (${marked})` : ""}`));
    }
  }
  return out.join("\n");
}

/** Minutes to read, at 230 words a minute. */
export function minutes(post: Post): number {
  return Math.max(1, Math.round(markdown(post).split(/\s+/).length / 230));
}
