import { expect, test } from "@playwright/test";
import { MOCK_PROJECT_ID, mockTranscribedProject } from "./helpers/mockProject";

/**
 * Your presets: the current style saved under a name (on the real API, with the account), applied
 * again from its tile, and deleted. Names are unique per run: workers share the one account.
 */
test.describe("Your presets", () => {
  let saved: () => Record<string, unknown>;

  test.beforeEach(async ({ page }) => {
    saved = await mockTranscribedProject(page, "Presets");
    await page.goto(`/projects/${MOCK_PROJECT_ID}`);
  });

  /** What tells looks apart, from the style the editor saved. */
  const savedLook = () => {
    const style = saved().style_config as Record<string, unknown> | null;
    return style
      ? JSON.stringify([style.font, style.text_color, style.background, style.animation])
      : undefined;
  };

  test("a saved preset is listed, applies its style, and can be deleted", async ({ page }) => {
    const name = `Mine ${Date.now()}`;
    const looks = page.getByTestId("saved-looks");

    // The style to keep: a built-in other than the default, so applying it later is visible.
    const second = page.locator('[data-testid^="preset-builtin:"]').nth(1);
    await second.click();
    await expect.poll(savedLook).not.toBeUndefined();
    const kept = savedLook();

    await page.getByTestId("save-look").click();
    await page.getByTestId("look-name").fill(name);
    await page.getByTestId("look-name").press("Enter");
    const tile = looks.getByRole("button", { name, exact: true });
    await expect(tile).toBeVisible();
    await expect(tile).toHaveAttribute("aria-pressed", "true");

    // Another look, then back to the saved one from its tile.
    await page.locator('[data-testid^="preset-builtin:"]').first().click();
    await expect.poll(savedLook).not.toBe(kept);
    await tile.click();
    await expect.poll(savedLook).toBe(kept);

    // It is kept with the account: still there after a reload.
    await page.reload();
    const again = page.getByTestId("saved-looks").getByRole("button", { name, exact: true });
    await expect(again).toBeVisible();

    page.once("dialog", (d) => d.accept());
    await page.getByRole("button", { name: `Delete ${name}` }).click();
    await expect(again).toHaveCount(0);
  });
});
