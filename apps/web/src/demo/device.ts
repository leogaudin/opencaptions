/** What a visitor is on, as far as the page's buttons care: the app runs on Apple's devices only. */

export type Device = "iphone" | "mac" | "other";

/** An iPad says it is a Mac, but no Mac has a touch screen. */
export function deviceOf(browser: { userAgent: string; maxTouchPoints: number }): Device {
  if (/iPhone|iPad|iPod/.test(browser.userAgent)) return "iphone";
  if (!/Macintosh/.test(browser.userAgent)) return "other";
  return browser.maxTouchPoints > 1 ? "iphone" : "mac";
}
