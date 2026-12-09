import { expect, test } from "@playwright/test";
import { MOCK_PROJECT_ID, mockTranscribedProject } from "./helpers/mockProject";

test("a vertical video can show where Reels, TikTok and Shorts put their buttons", async ({
  page,
}) => {
  await mockTranscribedProject(page, "Zones");
  await page.goto(`/projects/${MOCK_PROJECT_ID}`);
  const toggle = page.getByTestId("safe-zones");
  await expect(toggle).toHaveAttribute("aria-pressed", "false");
  await expect(page.getByTestId("safe-zone")).toHaveCount(0);
  await toggle.click();
  await expect(page.getByTestId("safe-zone")).toHaveCount(3);
  // Remembered in this browser.
  await page.reload();
  await expect(page.getByTestId("safe-zone")).toHaveCount(3);
  await page.getByTestId("safe-zones").click();
  await expect(page.getByTestId("safe-zone")).toHaveCount(0);
});

test("a landscape video has no such zones, and no button for them", async ({ page }) => {
  await mockTranscribedProject(page, "Wide", { videoSize: { width: 1920, height: 1080 } });
  await page.goto(`/projects/${MOCK_PROJECT_ID}`);
  await expect(page.getByTestId("transport")).toBeVisible();
  await expect(page.getByTestId("safe-zones")).toHaveCount(0);
});
