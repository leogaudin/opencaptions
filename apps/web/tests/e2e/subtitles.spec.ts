import { expect, type Page, test } from "@playwright/test";
import { MOCK_PROJECT_ID, mockTranscribedProject, type Transcript } from "./helpers/mockProject";

const SRT = `1
00:00:00,500 --> 00:00:01,500
Bonjour tout

2
00:00:02,000 --> 00:00:03,000
- le monde
`;

const file = (name: string, text: string) => ({
  name,
  mimeType: "application/x-subrip",
  buffer: Buffer.from(text),
});

const savedWords = (saved: () => Record<string, unknown>) =>
  (saved().transcript as Transcript).segments.flatMap((s) => s.words.map((w) => w.text));

/** Every transcription the page asks for. */
async function transcriptions(page: Page): Promise<unknown[]> {
  const asked: unknown[] = [];
  await page.route("**/api/v1/projects/*/transcribe", (route) => {
    asked.push(route.request().postDataJSON());
    return route.fulfill({ status: 500, json: { detail: "not in this test" } });
  });
  return asked;
}

// Importing into a project's transcript is the text dialog's (transcript-text.spec.ts).
test.describe("A new project from subtitles", () => {
  test("a new project captions from a subtitles file instead of transcribing", async ({ page }) => {
    const saved = await mockTranscribedProject(page, "From subtitles", {
      transcript: {
        schema_version: 1,
        language: "en",
        language_detection: "auto",
        duration: 4,
        segments: [],
      },
    });
    const asked = await transcriptions(page);
    await page.route("**/api/v1/projects", (route) =>
      route.request().method() === "POST"
        ? route.fulfill({
            status: 201,
            json: { ...saved(), transcript: null, title: "From subtitles" },
          })
        : route.fallback(),
    );

    await page.goto("/upload");
    await page.getByTestId("mode-url").click();
    await page.getByTestId("video-url").fill("https://example.com/talk.mp4");
    await page.getByTestId("title").fill("Talk");
    await page.getByTestId("next").click();
    await page.getByTestId("language-fr").click();
    await page.getByTestId("subtitles-file").setInputFiles(file("talk.srt", SRT));
    await expect(page.getByTestId("subtitles-chosen")).toContainText("talk.srt");
    await page.getByTestId("submit").click();

    await expect(page).toHaveURL(new RegExp(`/projects/${MOCK_PROJECT_ID}$`));
    expect(savedWords(saved)).toEqual(["Bonjour", "tout", "le", "monde"]);
    expect((saved().transcript as Transcript).language).toBe("fr");
    expect(asked).toEqual([]);
  });
});
