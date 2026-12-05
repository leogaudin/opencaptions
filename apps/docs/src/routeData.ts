// Names each page's link card (src/pages/og) and Markdown copy (src/pages/[...slug].md.ts) in its head, where an agent that
// lands on the web page finds it.
import { defineRouteMiddleware } from "@astrojs/starlight/route-data";
import { markdownUrl, SITE } from "./lib/pages";

export const onRequest = defineRouteMiddleware(({ locals }) => {
  const { entry, head } = locals.starlightRoute;
  if (entry.id === "404") return;
  head.push({ tag: "link", attrs: { rel: "alternate", type: "text/markdown", href: markdownUrl(entry.id) } });
  // The page's own link card instead of the site's (astro.config.ts).
  const card = `${SITE}/og/${entry.id}.png`;
  for (let i = head.length - 1; i >= 0; i--) {
    const { tag, attrs } = head[i];
    if (tag === "meta" && (attrs?.property === "og:image" || attrs?.name === "twitter:image")) head.splice(i, 1);
  }
  head.push(
    { tag: "meta", attrs: { property: "og:image", content: card } },
    { tag: "meta", attrs: { name: "twitter:image", content: card } },
  );
});
