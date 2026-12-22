import { expect, test } from "@playwright/test";
import { MOCK_PROJECT_ID, mockTranscribedProject, type Transcript } from "./helpers/mockProject";

const TEXT = "It stopped because everyone was terrified.";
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
      text: TEXT,
      words: TEXT.split(" ").map((text, i) => ({
        text,
        start: i / 2,
        end: (i + 1) / 2,
        confidence: 1,
      })),
    },
  ],
};

test("the word that carries a sentence is marked in one step, which undo takes back", async ({
  page,
}) => {
  const saved = await mockTranscribedProject(page, "Emphasis test", { transcript: TRANSCRIPT });
  const marked = () =>
    ((saved().transcript as Transcript | undefined)?.segments ?? []).flatMap((s) =>
      s.words.filter((w) => (w as { emphasis?: boolean }).emphasis).map((w) => w.text),
    );
  await page.goto(`/projects/${MOCK_PROJECT_ID}`);
  await page.getByTestId("emphasize-key-words").click();
  await expect.poll(marked).toEqual(["terrified."]);
  await page.getByTestId("undo").click();
  await expect.poll(marked).toEqual([]);
});
