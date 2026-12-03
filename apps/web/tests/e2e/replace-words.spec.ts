import { expect, test } from "@playwright/test";
import { MOCK_PROJECT_ID, mockTranscribedProject, type Transcript } from "./helpers/mockProject";

const word = (text: string, start: number, end: number) => ({ text, start, end, confidence: 1 });

const TRANSCRIPT: Transcript = {
  schema_version: 1,
  language: "en",
  language_detection: "manual",
  duration: 4,
  segments: [
    {
      id: "a",
      start: 0,
      end: 3,
      text: "Jon, um, met jon.",
      words: [word("Jon,", 0, 0.5), word("um,", 0.5, 1), word("met", 1, 2), word("jon.", 2, 3)],
    },
  ],
};

test.describe("Replace words", () => {
  let saved: () => Record<string, unknown>;
  const savedWords = () =>
    (saved().transcript as Transcript).segments.flatMap((s) => s.words.map((w) => w.text));

  test.beforeEach(async ({ page }) => {
    saved = await mockTranscribedProject(page, "Replace test", { transcript: TRANSCRIPT });
    await page.goto(`/projects/${MOCK_PROJECT_ID}`);
    await page.getByTestId("replace-words-open").click();
  });

  test("a word is put right everywhere, keeping its punctuation", async ({ page }) => {
    await page.getByTestId("replace-words-find").fill("jon");
    await page.getByTestId("replace-words-with").fill("John");
    await expect(page.getByTestId("replace-words-status")).toHaveText("Found: 2");
    // Each place is shown with the words around it before anything changes.
    await expect(page.getByTestId("replace-words-places").locator("mark")).toHaveText([
      "Jon,",
      "jon.",
    ]);
    await page.getByTestId("replace-words-apply").click();
    await expect(page.getByTestId("replace-words-status")).toContainText("Replaced: 2");
    await expect.poll(savedWords).toEqual(["John,", "um,", "met", "John."]);
  });

  test("a filler word replaced with nothing is removed, and nothing found says so", async ({
    page,
  }) => {
    await page.getByTestId("replace-words-find").fill("UM");
    await expect(page.getByTestId("replace-words-status")).toContainText("removed");
    await page.getByTestId("replace-words-apply").click();
    await expect.poll(savedWords).toEqual(["Jon,", "met", "jon."]);
    // With the case matched, "jon" is no longer "Jon,".
    await page.getByTestId("replace-words-find").fill("jon");
    await page.getByTestId("replace-words-match-case").check();
    await expect(page.getByTestId("replace-words-status")).toContainText("Found: 1");
    await page.getByTestId("replace-words-find").fill("zebra");
    await expect(page.getByTestId("replace-words-status")).toHaveText("Not in the captions.");
    await expect(page.getByTestId("replace-words-apply")).toBeDisabled();
  });
});
