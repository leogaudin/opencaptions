import assert from "node:assert/strict";
import { test } from "node:test";
import { deviceOf } from "../../src/demo/device.ts";

const MAC =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/26.0 Safari/605.1.15";
const PHONE =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148";

test("the page knows which devices the app runs on", () => {
  assert.equal(deviceOf({ userAgent: PHONE, maxTouchPoints: 5 }), "iphone");
  assert.equal(deviceOf({ userAgent: MAC, maxTouchPoints: 0 }), "mac");
  assert.equal(deviceOf({ userAgent: MAC, maxTouchPoints: 5 }), "iphone", "an iPad says Macintosh");
  for (const system of [
    "Windows NT 10.0; Win64; x64",
    "X11; Linux x86_64",
    "Linux; Android 16; Pixel 10",
  ])
    assert.equal(deviceOf({ userAgent: `Mozilla/5.0 (${system})`, maxTouchPoints: 5 }), "other");
});
