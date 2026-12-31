// The picture a link to the blog shows in a chat, a feed or a search result (og:image), drawn
// at build time in the look of the site's own card (/og.png): the icon, a title in heavy type,
// one line at the bottom, on yellow. Satori lays the text out as shapes, sharp turns them into a PNG.
//
// The heavy type is Inter-Black.ttf, beside this file: the engine's Inter.ttf set at weight 900 with
// the Latin letters kept (fonttools' instancer and subset), because satori reads no variable font.
// The engine's Inter and the site's icon are read from the repository (the Dockerfiles mirror these
// paths); the build runs in apps/blog or apps/docs.
import { readFile } from "node:fs/promises";
import satori from "satori";
import sharp from "sharp";

export const CARD = { width: 1200, height: 630 };

let files: Promise<[Buffer, Buffer, string]> | undefined;
const read = () =>
  (files ??= Promise.all([
    readFile("src/lib/Inter-Black.ttf"),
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
  /** At the bottom: who, when, how long. */
  footer: string;
  /** Beside the name at the top; the documentation site draws its cards with this file too. */
  section?: string;
}

/** The card as PNG bytes. */
export async function card({ title, subtitle, footer, section = "Blog" }: Card): Promise<Uint8Array<ArrayBuffer>> {
  const [black, inter, icon] = await read();
  // Long titles step down so they stay within three lines, and one with a line under it leaves it room.
  const size = title.length > 50 || subtitle ? 80 : 96;
  const tree = div(
    {
      width: CARD.width,
      height: CARD.height,
      boxSizing: "border-box",
      flexDirection: "column",
      justifyContent: "space-between",
      padding: "56px 80px",
      background: "#FFE100",
      color: "#0b0b0c",
      fontFamily: "Inter",
    },
    div(
      { alignItems: "center", gap: 14, marginLeft: -9 },
      {
        type: "img",
        props: { src: `data:image/svg+xml;base64,${Buffer.from(icon).toString("base64")}`, style: { width: 84, height: 84 } },
      },
      div({ fontFamily: "Inter Black", fontSize: 44, letterSpacing: -1.8 }, "OpenCaptions"),
      div({ fontSize: 40, color: "#5c5000" }, section),
    ),
    div(
      { flexDirection: "column", gap: 22, width: "100%" },
      div({ fontFamily: "Inter Black", fontSize: size, lineHeight: 1, letterSpacing: size * -0.035, width: "100%" }, title),
      ...(subtitle ? [div({ fontSize: 32, lineHeight: 1.35, color: "#3a3300", width: "100%" }, subtitle)] : []),
    ),
    div({ fontFamily: "Inter Black", fontSize: 30, letterSpacing: -0.5 }, footer),
  );
  const svg = await satori(tree, {
    ...CARD,
    fonts: [
      { name: "Inter Black", data: black, weight: 900, style: "normal" },
      { name: "Inter", data: inter, weight: 400, style: "normal" },
    ],
  });
  return Uint8Array.from(await sharp(Buffer.from(svg)).png().toBuffer());
}
