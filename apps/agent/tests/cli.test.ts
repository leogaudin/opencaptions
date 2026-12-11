/** The command line's own answers: help and mistyped options, with no video and no server. */
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const cli = fileURLToPath(new URL("../src/cli.ts", import.meta.url));
const run = (...args: string[]) =>
  spawnSync(process.execPath, [cli, ...args], { encoding: "utf8" });

test("--help after a command prints the help", () => {
  for (const args of [
    ["caption", "--help"],
    ["caption", "clip.mp4", "-h"],
    ["models", "--help"],
  ]) {
    const r = run(...args);
    assert.equal(r.status, 0, args.join(" "));
    assert.match(r.stdout, /opencaptions caption <video or link>/);
  }
});

test("an unknown option is a short usage error, not a stack trace", () => {
  const r = run("caption", "clip.mp4", "--colour", "red");
  assert.equal(r.status, 2);
  assert.match(r.stderr, /Unknown option '--colour'/);
  assert.match(r.stderr, /opencaptions --help/);
  assert.doesNotMatch(r.stderr, /\bat \S+ \(/);
});
