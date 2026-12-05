// The picture a link to the blog shows in a chat, a feed or a search result (og:image), drawn
// at build time in the look of the site's own card (/og.png): the icon, a title in heavy type,
// one line in yellow. Satori lays the text out as shapes, sharp turns them into a PNG.
//
// The type is the engine's own font files and the icon is the site's, read from the repository
// (the web Dockerfile mirrors these paths); the build runs in apps/blog.
import { readFile } from "node:fs/promises";
import satori from "satori";
import sharp from "sharp";

export const CARD = { width: 1200, height: 630 };

let files: Promise<[Buffer, Buffer, string]> | undefined;
const read = () =>
  (files ??= Promise.all([
    readFile("../engine/fonts/Poppins-ExtraBold.ttf"),
    readFile("../engine/fonts/Inter.ttf"),
    readFile("../web/demo-public/favicon.svg", "utf8"),
  ]));

interface Node {
  type: string;
  props: { style?: Record<string, string | number>; src?: string; children?: (Node | string)[] };
}

const div = (style: Node["props"]["style"], ...children: (Node | string)[]): Node => ({
  type: "div",
  props: { style: { display: "flex", ...style }, children },
});

export interface Card {
  /** The big line: a post's title. */
  title: string;
  /**
   * Under it, smaller. A post's card leaves it out: its title fills the card, and a link
   * preview prints the description under the picture anyway.
   */
  subtitle?: string;
  /** At the bottom, in yellow: who, when, how long. */
  footer: string;
  /** Beside the name at the top; the documentation site draws its cards with this file too. */
  section?: string;
}

/** The card as PNG bytes. */
export async function card({ title, subtitle, footer, section = "Blog" }: Card): Promise<Uint8Array<ArrayBuffer>> {
  const [poppins, inter, icon] = await read();
  // Long titles step down so they stay within three lines.
  const size = title.length > 50 ? 72 : 84;
  const tree = div(
    {
      width: CARD.width,
      height: CARD.height,
      boxSizing: "border-box",
      flexDirection: "column",
      justifyContent: "space-between",
      padding: "72px 80px",
      background: "#0a0a0a",
      color: "#ffffff",
      fontFamily: "Inter",
    },
    div(
      { alignItems: "center", gap: 24 },
      {
        type: "img",
        props: { src: `data:image/svg+xml;base64,${Buffer.from(icon).toString("base64")}`, style: { width: 84, height: 84 } },
      },
      div({ fontFamily: "Poppins", fontSize: 44, letterSpacing: -0.5 }, "OpenCaptions"),
      div({ fontSize: 40, color: "#8a8a8a" }, section),
    ),
    div(
      { flexDirection: "column", gap: 22, width: "100%" },
      div({ fontFamily: "Poppins", fontSize: size, lineHeight: 1.08, letterSpacing: -1.5, width: "100%" }, title),
      ...(subtitle ? [div({ fontSize: 32, lineHeight: 1.35, color: "#c8c8c8", width: "100%" }, subtitle)] : []),
    ),
    div({ fontFamily: "Poppins", fontSize: 30, color: "#ffe100" }, footer),
  );
  const svg = await satori(tree, {
    ...CARD,
    fonts: [
      { name: "Poppins", data: poppins, weight: 800, style: "normal" },
      { name: "Inter", data: inter, weight: 400, style: "normal" },
    ],
  });
  return Uint8Array.from(await sharp(Buffer.from(svg)).png().toBuffer());
}
