import { expect, test } from "@playwright/test";

import {
  completedTranscriptionJob,
  MOCK_PROJECT_ID,
  mockTranscribedProject,
} from "./helpers/mockProject";

const PROJECT_ID = MOCK_PROJECT_ID;

test.describe("Local Whisper model selection", () => {
  test("selected upload model is sent while OpenAI receives no local model", async ({ page }) => {
    const realSettings = await (await page.request.get("/api/v1/settings")).json();
    await page.route("**/api/v1/settings", (route) =>
      route.fulfill({
        status: 200,
        contentType: "application/json",
        body: JSON.stringify({
          ...realSettings,
          transcription: { ...realSettings.transcription, openai_configured: true },
        }),
      }),
    );
    await page.route("**/api/v1/projects", async (route) => {
      if (route.request().method() !== "POST") return route.fallback();
      await route.fulfill({
        status: 201,
        contentType: "application/json",
        body: JSON.stringify({ id: PROJECT_ID }),
      });
    });

    const bodies: Record<string, unknown>[] = [];
    await page.route(`**/api/v1/projects/${PROJECT_ID}/transcribe`, async (route) => {
      bodies.push(route.request().postDataJSON() as Record<string, unknown>);
      await route.fulfill({
        status: 202,
        contentType: "application/json",
        body: JSON.stringify(completedTranscriptionJob()),
      });
    });

    await page.goto("/upload");
    await page.getByTestId("file-input").setInputFiles({
      name: "model-test.mp4",
      mimeType: "video/mp4",
      buffer: Buffer.from("not decoded because upload is intercepted"),
    });
    await page.getByTestId("next").click();
    await page.getByTestId("model-small").click();
    await page.getByTestId("submit").click();
    await expect.poll(() => bodies.length).toBe(1);
    expect(bodies[0]).toMatchObject({ provider: "local", model: "small", language: "en" });

    await page.goto("/upload");
    await page.getByTestId("file-input").setInputFiles({
      name: "openai-test.mp4",
      mimeType: "video/mp4",
      buffer: Buffer.from("intercepted"),
    });
    await page.locator("select#provider").selectOption("openai");
    await page.getByTestId("next").click();
    await page.getByTestId("submit").click();
    await expect.poll(() => bodies.length).toBe(2);
    expect(bodies[1]).toMatchObject({ provider: "openai", language: "en" });
    expect(bodies[1]).not.toHaveProperty("model");

    await page.goto("/upload");
    await page.getByTestId("mode-url").click();
    await page.getByTestId("video-url").fill("https://example.com/video.mp4");
    await page.getByTestId("title").fill("URL model test");
    await page.getByTestId("next").click();
    await page.getByTestId("model-small").click();
    await page.getByTestId("submit").click();
    await expect.poll(() => bodies.length).toBe(3);
    expect(bodies[2]).toMatchObject({ provider: "local", model: "small", language: "en" });
  });

  test("the models follow the language, one recommended, and auto-detect is never offered", async ({
    page,
  }) => {
    await page.goto("/upload");
    await page.getByTestId("file-input").setInputFiles({
      name: "languages.mp4",
      mimeType: "video/mp4",
      buffer: Buffer.from("not sent"),
    });
    await page.getByTestId("next").click();
    // Every language a model covers, the browser's chosen.
    await expect(page.getByTestId("language-list")).toBeVisible();
    await expect(page.getByTestId("language-ja")).toBeVisible();
    await expect(page.getByTestId("language-auto")).toHaveCount(0);
    await expect(page.getByTestId("language-en").locator("input")).toBeChecked();
    // English: Parakeet covers it and is recommended, and chosen.
    const parakeet = page.getByTestId("model-parakeet-ultra");
    await expect(parakeet.getByTestId("recommended")).toBeVisible();
    await expect(parakeet.locator("input")).toBeChecked();

    // Japanese: Parakeet does not cover it, so it is not offered; Whisper is recommended instead.
    await page.getByTestId("language-ja").click();
    await expect(parakeet).toHaveCount(0);
    const whisper = page.getByTestId("model-large-v3-turbo");
    await expect(whisper.getByTestId("recommended")).toBeVisible();
    await expect(whisper.locator("input")).toBeChecked();

    await page.getByTestId("language-search").fill("germ");
    await expect(page.getByTestId("language-de")).toBeVisible();
    await expect(page.getByTestId("language-fr")).toHaveCount(0);
  });

  test("unchanged editor picker preserves defaults; changed picker selects local model", async ({
    page,
  }) => {
    await mockTranscribedProject(page, "Model picker test");
    const bodies: Record<string, unknown>[] = [];
    await page.route(`**/api/v1/projects/${PROJECT_ID}/transcribe`, async (route) => {
      bodies.push(route.request().postDataJSON() as Record<string, unknown>);
      await route.fulfill({
        status: 202,
        contentType: "application/json",
        body: JSON.stringify(completedTranscriptionJob()),
      });
    });

    await page.goto(`/projects/${PROJECT_ID}`);
    await page.getByTestId("retranscribe").click();
    await page.getByTestId("retranscribe-confirm").click();
    await expect.poll(() => bodies.length).toBe(1);
    expect(bodies[0]).toEqual({});

    // Reload resets the mocked completed job held by the editor store.
    await page.reload();
    // Pick a curated model that is NOT the live default, so this is a genuine
    // change: selecting the already-selected option fires no change event.
    const settings = await (await page.request.get("/api/v1/settings")).json();
    const changedModel = settings.transcription.model === "small" ? "large-v3-turbo" : "small";
    await page.getByTestId("retranscribe").click();
    await page.getByTestId(`model-${changedModel}`).click();
    await page.getByTestId("retranscribe-confirm").click();
    await expect.poll(() => bodies.length).toBe(2);
    expect(bodies[1]).toEqual({ provider: "local", model: changedModel });
  });
  test("re-transcribing offers the choices a new project does", async ({ page }) => {
    await mockTranscribedProject(page, "Same choices");
    const bodies: Record<string, unknown>[] = [];
    await page.route(`**/api/v1/projects/${PROJECT_ID}/transcribe`, async (route) => {
      bodies.push(route.request().postDataJSON() as Record<string, unknown>);
      await route.fulfill({
        status: 202,
        contentType: "application/json",
        body: JSON.stringify(completedTranscriptionJob()),
      });
    });

    await page.goto(`/projects/${PROJECT_ID}`);
    await page.getByTestId("retranscribe").click();
    // The provider, the models and the languages, as on the upload page.
    await expect(page.locator("select#provider")).toBeVisible();
    await expect(page.getByTestId("model-list")).toBeVisible();
    await expect(page.getByTestId("language-list")).toBeVisible();
    await expect(page.getByTestId("language-en").locator("input")).toBeChecked();
    await page.getByTestId("language-fr").click();
    await page.getByTestId("retranscribe-confirm").click();
    await expect.poll(() => bodies.length).toBe(1);
    expect(bodies[0]).toEqual({ language: "fr" });
  });
});
