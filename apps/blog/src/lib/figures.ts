// The caption under each figure that has no caption prop, kept here so the figure and the post's
// Markdown copy (posts.ts) say the same thing. A figure missing from this list stops the build.
export const FIGURES: Record<string, string> = {
  Fingerprint:
    "The engine's own test, running in this page: one scene drawn at 0, 0.25, 0.6, 1.2 and 3.2 seconds, every byte of the five frames folded into one 64-bit fingerprint, and compared with the fingerprint the native Rust test wrote.",
  BlurRounding:
    "The same faint glow, blurred both ways. Raise the brightness the way an HDR screen raises a caption, and the steps between whole bytes turn into rings. A sketch of the arithmetic in JavaScript, one colour channel.",
};
