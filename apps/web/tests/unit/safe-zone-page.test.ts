/** The safe zone page says the same in every language it is written in. */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { PAGE_LANGUAGES, safeZonePage } from "../../scripts/safe-zone-page.ts";

const html = readFileSync(new URL("../../safe-zones.html", import.meta.url), "utf8");
const script = readFileSync(new URL("../../src/demo/safe-zones.ts", import.meta.url), "utf8");
const texts = JSON.parse(
  readFileSync(new URL("../../src/demo/safe-zones.locales.json", import.meta.url), "utf8"),
) as Record<string, Record<string, string>>;

test("every page is whole: no text or size left to fill, its own address, and links to the others", () => {
  for (const code of PAGE_LANGUAGES) {
    const page = safeZonePage(html, code);
    assert.ok(!/\{\{|%[a-zA-Z]+%/.test(page), code);
    assert.match(page, new RegExp(`<html lang="${code}">`));
    const address = `https://opencaptions.app/safe-zones/${code === "en" ? "" : `${code}/`}`;
    assert.ok(page.includes(`<link rel="canonical" href="${address}" />`), code);
    for (const other of PAGE_LANGUAGES) assert.ok(page.includes(`hreflang="${other}"`), other);
  }
});

test("every language has the texts of the page and of its script, and none that neither uses", () => {
  const page = [...html.matchAll(/\{\{([\s\S]+?)\}\}/g)].map((m) => m[1]?.replace(/\s+/g, " "));
  const said = [...script.matchAll(/\bsay\(\s*"((?:[^"\\]|\\.)+)"/g)].map((m) => m[1]);
  const wanted = [...new Set([...page, ...said])].sort();
  for (const [code, own] of Object.entries(texts)) {
    assert.deepEqual(Object.keys(own).sort(), wanted, code);
  }
});

test("the site links each language to its own page", () => {
  const pages = readFileSync(new URL("../../src/demo/pages.ts", import.meta.url), "utf8");
  const listed = /SAFE_ZONE_LANGUAGES = (\[[^\]]+\])/.exec(pages)?.[1];
  assert.deepEqual(JSON.parse(listed ?? "[]").sort(), Object.keys(texts).sort());
});
