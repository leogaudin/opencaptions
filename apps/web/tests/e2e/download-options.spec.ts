import { expect, test } from "@playwright/test";
import { MOCK_PROJECT_ID, mockTranscribedProject } from "./helpers/mockProject";

const format = (id: string, label: string, transparent = false) => ({
  format: id,
  label,
  ready: false,
  download_url: `/api/v1/projects/${MOCK_PROJECT_ID}/download/${id}`,
  note: null,
  transparent,
});

test.describe("Download options", () => {
  test.beforeEach(async ({ page }) => {
    await mockTranscribedProject(page, "Options");
    // Registered after the helper's, so it wins: a 1080 × 1920, 30 fps video.
    await page.route(`**/api/v1/projects/${MOCK_PROJECT_ID}/exports`, (route) =>
      route.fulfill({
        json: {
          video: [format("mp4", "MP4 (H.264)"), format("mov", "MOV (ProRes)", true)],
          choices: {
            resolutions: ["original", "720"],
            frame_rates: ["original", "60"],
            source_resolution: 1080,
            source_fps: 30,
          },
          subtitles: { srt: "", vtt: "", json_url: "" },
        },
      }),
    );
  });

  test("the chosen size and frame rate go with the download, and are remembered", async ({
    page,
  }) => {
    const requested: Record<string, unknown>[] = [];
    await page.route(`**/api/v1/projects/${MOCK_PROJECT_ID}/download`, async (route) => {
      requested.push(route.request().postDataJSON() as Record<string, unknown>);
      await route.fulfill({
        json: { ready: true, download_url: `/api/v1/projects/${MOCK_PROJECT_ID}/download/mp4` },
      });
    });
    await page.route(`**/api/v1/projects/${MOCK_PROJECT_ID}/download/mp4?*`, (route) =>
      route.fulfill({ body: "video", contentType: "video/mp4" }),
    );

    await page.goto(`/projects/${MOCK_PROJECT_ID}`);
    await page.getByTestId("download-open").click();
    const options = page.getByTestId("download-options");
    // Absolute values, smallest first; the video's own size is named by its pixels.
    await expect(options.getByRole("button", { name: "Original" })).toHaveCount(0);
    await expect(options.getByRole("button", { name: /^(720p|1080p)$/ })).toHaveText([
      "720p",
      "1080p",
    ]);
    await expect(options.getByRole("button", { name: "4K" })).toHaveCount(0);
    await expect(options.getByRole("button", { name: /^\d+ fps$/ })).toHaveText([
      "30 fps",
      "60 fps",
    ]);
    await expect(options.getByRole("button", { name: /best|balanced/i })).toHaveCount(0);
    await options.getByRole("button", { name: "720p" }).click();
    await options.getByRole("button", { name: "60 fps" }).click();
    const saved = page.waitForEvent("download");
    await page.getByRole("radio", { name: /MP4 \(H\.264\)/ }).check({ force: true });
    await page.getByTestId("download-confirm").click();
    const download = await saved;

    expect(requested[0]).toEqual({
      format: "mp4",
      resolution: "720",
      frame_rate: "60",
      background: "video",
    });
    const query = new URL(download.url()).searchParams;
    expect(Object.fromEntries(query)).toEqual({
      resolution: "720",
      frame_rate: "60",
      background: "video",
    });

    await page.reload();
    await page.getByTestId("download-open").click();
    await expect(
      page.getByTestId("download-options").getByRole("button", { name: "720p" }),
    ).toHaveClass(/bg-primary/);
  });

  test("a green screen is asked for with the download and is not remembered", async ({ page }) => {
    const requested: Record<string, unknown>[] = [];
    await page.route(`**/api/v1/projects/${MOCK_PROJECT_ID}/download`, async (route) => {
      requested.push(route.request().postDataJSON() as Record<string, unknown>);
      await route.fulfill({
        json: { ready: true, download_url: `/api/v1/projects/${MOCK_PROJECT_ID}/download/mp4` },
      });
    });
    await page.route(`**/api/v1/projects/${MOCK_PROJECT_ID}/download/mp4?*`, (route) =>
      route.fulfill({ body: "video", contentType: "video/mp4" }),
    );

    await page.goto(`/projects/${MOCK_PROJECT_ID}`);
    await page.getByTestId("download-open").click();
    const options = page.getByTestId("download-options");
    await options.getByRole("button", { name: "Green screen" }).click();
    await expect(options.getByText(/key out in your editor/)).toBeVisible();
    const saved = page.waitForEvent("download");
    await page.getByRole("radio", { name: /MP4 \(H\.264\)/ }).check({ force: true });
    await page.getByTestId("download-confirm").click();
    const download = await saved;

    expect(requested[0]?.background).toBe("green");
    expect(new URL(download.url()).searchParams.get("background")).toBe("green");

    // Not remembered: a later save must not be captions only by surprise.
    await page.reload();
    await page.getByTestId("download-open").click();
    await expect(
      page.getByTestId("download-options").getByRole("button", { name: "Video" }),
    ).toHaveClass(/bg-primary/);
  });

  test("a transparent background is offered in a format that carries one, and asked for", async ({
    page,
  }) => {
    const requested: Record<string, unknown>[] = [];
    await page.route(`**/api/v1/projects/${MOCK_PROJECT_ID}/download`, async (route) => {
      requested.push(route.request().postDataJSON() as Record<string, unknown>);
      await route.fulfill({ status: 202, json: { ready: false, job_id: null } });
    });
    await page.goto(`/projects/${MOCK_PROJECT_ID}`);
    await page.getByTestId("download-open").click();
    const options = page.getByTestId("download-options");
    await page.getByRole("radio", { name: /MP4 \(H\.264\)/ }).check({ force: true });
    await expect(options.getByRole("button", { name: "Transparent" })).toHaveCount(0);
    await page.getByRole("radio", { name: /MOV \(ProRes\)/ }).check({ force: true });
    await options.getByRole("button", { name: "Transparent" }).click();
    await expect(options.getByText(/soft edges/)).toBeVisible();
    // MP4 has no alpha channel: choosing it puts the video back.
    await page.getByRole("radio", { name: /MP4 \(H\.264\)/ }).check({ force: true });
    await expect(options.getByRole("button", { name: "Video" })).toHaveClass(/bg-primary/);
    await page.getByRole("radio", { name: /MOV \(ProRes\)/ }).check({ force: true });
    await options.getByRole("button", { name: "Transparent" }).click();
    await page.getByTestId("download-confirm").click();
    await expect.poll(() => requested[0]?.background).toBe("transparent");
    expect(requested[0]?.format).toBe("mov");
  });
});
