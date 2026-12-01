/**
 * Shared UI class fragments: single source of truth so the header and the page
 * content below it can't drift apart.
 */

/**
 * App-shell horizontal rhythm: full-bleed width with responsive side padding.
 * Applied identically to the header's inner row and to every page's outer
 * wrapper, so their left/right edges align at every viewport width AND the nav
 * cluster sits a deliberate, constant inset from the viewport edge, instead of
 * drifting inward behind the old centred `container` max-width cap.
 */
export const shellX = "px-4 sm:px-6 lg:px-8";

/**
 * Non-accent icon button: a round control on the muted surface, as in the iOS app. Only the
 * primary action keeps the filled yellow accent.
 */
export const iconButtonClass =
  "inline-flex h-9 w-9 items-center justify-center rounded-full bg-muted text-foreground transition-colors hover:bg-muted/70 disabled:opacity-50";

/** A text field in a form. */
export const inputClass = "w-full rounded-md border border-border bg-card px-3 py-2 text-sm";

/** A failure shown in a form or on a page. */
export const errorBoxClass =
  "rounded-md border border-destructive/40 bg-destructive/10 p-3 text-sm text-destructive";

/** A form's main button, across its width. */
export const submitButtonClass =
  "w-full rounded-md bg-primary text-primary-foreground px-4 py-2 text-sm font-medium hover:opacity-90 disabled:opacity-50";
