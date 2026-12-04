// Names each page's Markdown copy (src/pages/[...slug].md.ts) in its head, where an agent that
// lands on the web page finds it.
import { defineRouteMiddleware } from "@astrojs/starlight/route-data";
import { markdownUrl } from "./lib/pages";

export const onRequest = defineRouteMiddleware(({ locals }) => {
  const { entry, head } = locals.starlightRoute;
  if (entry.id === "404") return;
  head.push({ tag: "link", attrs: { rel: "alternate", type: "text/markdown", href: markdownUrl(entry.id) } });
});
