// The documentation for agents: every page as the Markdown it is written in (/<page>.md), all of
// them in one file (/llms-full.txt), and the index of both (/llms.txt), made from the pages
// themselves so no page is left out of them.
import { type CollectionEntry, getCollection } from "astro:content";
import { posix } from "node:path";

export const SITE = "https://docs.opencaptions.app";

type Page = CollectionEntry<"docs">;

/** The sidebar's groups (astro.config.ts), in its order: a heading and the pages it holds. */
const SECTIONS: [string, (id: string) => boolean][] = [
  ["Start", (id) => id === "index" || id.startsWith("getting-started/")],
  ["Guides", (id) => id.startsWith("guides/")],
  ["Self-hosting", (id) => id.startsWith("self-hosting/")],
  ["Use cases", (id) => id.startsWith("use-cases/")],
  ["Reference", (id) => id.startsWith("reference/") || id === "faq" || id === "support"],
  ["About the project", (id) => id.startsWith("project/")],
];

export const htmlUrl = (id: string): string => `${SITE}/${id === "index" ? "" : `${id}/`}`;
export const markdownUrl = (id: string): string => `${SITE}/${id}.md`;

/** The pages grouped as the sidebar shows them, each group in its sidebar order. */
export async function sections(): Promise<[string, Page[]][]> {
  const all = await getCollection("docs");
  const order = (p: Page) => (p.id === "index" ? -1 : (p.data.sidebar.order ?? Number.MAX_SAFE_INTEGER));
  const grouped = SECTIONS.map(([heading, holds]): [string, Page[]] => [
    heading,
    all.filter((p) => holds(p.id)).sort((a, b) => order(a) - order(b) || a.id.localeCompare(b.id)),
  ]);
  const placed = grouped.flatMap(([, pages]) => pages).length;
  if (placed !== all.length) throw new Error("A page of docs/ is in no section of src/lib/pages.ts");
  return grouped;
}

/**
 * A page's Markdown with its relative links to other pages made absolute, for llms-full.txt,
 * where the pages lose the folders those links count from.
 */
export function absolute(page: Page): string {
  const dir = posix.dirname(page.id);
  return (page.body ?? "").replace(
    /\]\((?![a-z][a-z0-9+.-]*:|[/#])([^)#\s]+)\.md(#[^)\s]*)?\)/gi,
    (_, path: string, anchor = "") => {
      const id = posix.normalize(posix.join(dir, path)).replace(/(^|\/)index$/, "") || "index";
      return `](${htmlUrl(id)}${anchor})`;
    },
  );
}
