/**
 * The safe zone checker (opencaptions.app/safe-zones/): a visitor's own video or picture under the
 * areas Reels, TikTok and Shorts cover, which are the editor's (`safeZones.json`). The file is opened
 * by the browser and goes nowhere. The page reads without this script; it only runs the tool.
 */
import data from "@/lib/safeZones.json";

const GUIDE = { width: 1080, height: 1920 };

function element<T extends HTMLElement>(id: string): T {
  const found = document.getElementById(id);
  if (!found) throw new Error(`#${id} is missing from safe-zones.html`);
  return found as T;
}

/** The page's own language, written into it by the build (`scripts/safe-zone-page.ts`); English is the key. */
const own = JSON.parse(element("texts").textContent || "{}") as Record<string, string>;
const say = (english: string, size = "") => (own[english] ?? english).replace("{size}", size);

const stage = element("stage");
const message = element("message");
const toggle = element<HTMLButtonElement>("toggle");
const file = element<HTMLInputElement>("file");

const zones = data.zones.map(({ x, y, w, h }) => {
  const zone = document.createElement("div");
  zone.className = "zone";
  for (const [side, share] of Object.entries({ left: x, top: y, width: w, height: h })) {
    zone.style.setProperty(side, `${share * 100}%`);
  }
  return stage.appendChild(zone);
});

let shown = true;
let vertical = true;
function drawZones(): void {
  for (const zone of zones) zone.hidden = !shown || !vertical;
  toggle.textContent = shown ? say("Hide the zones") : say("Show the zones");
  toggle.setAttribute("aria-pressed", String(shown));
}
toggle.addEventListener("click", () => {
  shown = !shown;
  drawZones();
});

/** Fits the stage to what was opened, and says whether the zones mean anything for it. */
function fit(width: number, height: number): void {
  stage.style.aspectRatio = `${width} / ${height}`;
  vertical = width / height <= data.max_ratio;
  const size = `${width} × ${height}`;
  message.textContent = vertical
    ? say("{size}. Anything under the stripes can be hidden by an app's buttons or text.", size)
    : say(
        "{size} is not vertical, so the apps show it smaller, with space around it for their buttons. Use a vertical video (1080 × 1920) to fill the screen.",
        size,
      );
  drawZones();
}

let opened: { url: string; view: HTMLElement } | undefined;
function open(picked: File): void {
  const url = URL.createObjectURL(picked);
  const fail = () => {
    message.textContent = say(
      "This browser cannot open that file. Try an MP4 video, or a JPEG or PNG picture.",
    );
  };
  let view: HTMLVideoElement | HTMLImageElement;
  if (picked.type.startsWith("image/")) {
    const image = new Image();
    image.alt = "";
    image.addEventListener("load", () => fit(image.naturalWidth, image.naturalHeight));
    view = image;
  } else {
    const video = document.createElement("video");
    Object.assign(video, { muted: true, loop: true, autoplay: true, playsInline: true });
    video.addEventListener("loadedmetadata", () =>
      // A file with sound only opens as a video of no size.
      video.videoWidth ? fit(video.videoWidth, video.videoHeight) : fail(),
    );
    view = video;
  }
  view.addEventListener("error", fail);
  view.src = url;
  document.getElementById("sample")?.remove();
  opened?.view.remove();
  if (opened) URL.revokeObjectURL(opened.url);
  opened = { url, view };
  stage.prepend(view);
}

file.addEventListener("change", () => {
  const picked = file.files?.[0];
  if (picked) open(picked);
  // The same file can be picked again.
  file.value = "";
});
for (const type of ["dragover", "dragleave", "drop"] as const) {
  // Anywhere on the page: a drop that missed the stage would leave the page for the file.
  document.addEventListener(type, (e) => {
    e.preventDefault();
    stage.classList.toggle("over", type === "dragover");
    const dropped = type === "drop" ? e.dataTransfer?.files[0] : undefined;
    if (dropped) open(dropped);
  });
}

element("guide").addEventListener("click", () => {
  const canvas = document.createElement("canvas");
  canvas.width = GUIDE.width;
  canvas.height = GUIDE.height;
  const ctx = canvas.getContext("2d");
  if (!ctx) return;
  ctx.fillStyle = "rgb(255 59 92 / 0.4)";
  for (const { x, y, w, h } of data.zones) {
    ctx.fillRect(
      Math.round(x * GUIDE.width),
      Math.round(y * GUIDE.height),
      Math.round(w * GUIDE.width),
      Math.round(h * GUIDE.height),
    );
  }
  canvas.toBlob((blob) => {
    if (!blob) return;
    const link = document.createElement("a");
    link.href = URL.createObjectURL(blob);
    link.download = "reels-tiktok-shorts-safe-zone-1080x1920.png";
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
  }, "image/png");
});

drawZones();
