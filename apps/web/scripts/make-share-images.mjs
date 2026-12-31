// The pictures a link to OpenCaptions shows, in the look of the App Store pictures (flat yellow, a
// heavy headline, tilted captioned videos): the site's card (demo-public/og.png), the repository's
// banner (.github/readme/banner.webp) and GitHub's social preview, which is uploaded by hand in the
// repository's settings. Run it from apps/web, then commit the first two:
//
//   node scripts/make-share-images.mjs <folder of stills> <where to write social-preview.png>
//
// The stills are frames captioned by the engine (en-1.png to en-3.png, 1080 x 1920). Their photos
// are not ours to hand out on their own, so they stay outside the repository.
import { execFileSync } from "node:child_process";
import { readFileSync, rmSync } from "node:fs";
import { join, resolve } from "node:path";
import { chromium } from "@playwright/test";

const [stills, out] = process.argv.slice(2);
if (!(stills && out)) throw new Error("usage: make-share-images.mjs <stills> <output folder>");
const root = resolve(import.meta.dirname, "../../..");
const data = (file, type) => `data:${type};base64,${readFileSync(file).toString("base64")}`;
const font = data(join(root, "apps/engine/fonts/Inter.ttf"), "font/ttf");
const icon = data(join(root, "apps/web/demo-public/favicon.svg"), "image/svg+xml");

// A card is [still, left, top, width, turn].
const share = {
  width: 1200,
  height: 630,
  left: 64,
  top: 56,
  size: 124,
  cards: [
    [2, 570, -40, 292, -5],
    [1, 878, 62, 292, 4],
  ],
};
const pictures = [
  { ...share, file: join(root, "apps/web/demo-public/og.png"), scale: 1 },
  { ...share, height: 640, width: 1280, file: join(resolve(out), "social-preview.png"), scale: 1 },
  {
    file: join(root, ".github/readme/banner.webp"),
    scale: 2,
    width: 1200,
    height: 460,
    left: 56,
    top: 48,
    size: 104,
    radius: 28,
    cards: [
      [2, 512, -14, 212, -5],
      [1, 742, 44, 212, 4],
      [3, 968, -6, 212, -3],
    ],
  },
];

const html = ({ width, height, left, top, size, radius = 0, cards }) => `<!doctype html><style>
@font-face{font-family:Inter;src:url(${font});font-weight:100 900}
*{box-sizing:border-box;margin:0}body{background:transparent;font-family:Inter;color:#0b0b0c}
main{position:relative;overflow:hidden;width:${width}px;height:${height}px;background:#FFE100;border-radius:${radius}px}
section{position:absolute;left:${left}px;top:${top}px;bottom:${top}px;display:flex;flex-direction:column;justify-content:space-between}
header{display:flex;align-items:center;gap:4px;font-size:32px;font-weight:800;letter-spacing:-.03em}
header img{width:68px;height:68px;margin:-8px 0 -8px -13px}
h1{font-size:${size}px;font-weight:900;line-height:.92;letter-spacing:-.05em;word-spacing:.07em}
p{font-size:27px;font-weight:600;line-height:1.3;letter-spacing:-.015em}
.c{position:absolute;border-radius:24px;box-shadow:0 10px 22px #4a3d0040}
</style><main>${cards
  .map(
    ([n, x, y, w, turn]) =>
      `<img class="c" src="${data(join(resolve(stills), `en-${n}.png`), "image/png")}" style="left:${x}px;top:${y}px;width:${w}px;transform:rotate(${turn}deg)">`,
  )
  .join(
    "",
  )}<section><header><img src="${icon}">OpenCaptions</header><h1>Say it.<br>See it.</h1><p>Animated captions for your videos.<br>Free and open source.</p></section></main>`;

const browser = await chromium.launch({ channel: "chrome" });
for (const picture of pictures) {
  const { width, height, scale, file } = picture;
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: scale });
  await page.setContent(html(picture));
  await page.evaluate(() => document.fonts.ready);
  const shot = `${file}.tmp.png`;
  await page.screenshot({ path: shot, omitBackground: true });
  // Small enough for every chat to show it: some ignore a card over 300 KB.
  const args = file.endsWith(".webp") ? ["-quality", "86"] : ["-colors", "256", "-strip"];
  execFileSync("magick", [shot, ...args, file.endsWith(".webp") ? file : `PNG8:${file}`]);
  rmSync(shot);
  await page.close();
}
await browser.close();
