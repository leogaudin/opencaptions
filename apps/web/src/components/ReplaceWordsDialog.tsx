/**
 * Replace words: a word (or a run of them) the transcription got wrong everywhere, put right in one
 * go, or a filler word removed everywhere. The engine finds and replaces (`edit::replace_words`):
 * whatever the punctuation around the words, and their case unless it must match, each replacement keeping the timing of the
 * word it stands for. One replacement is one undo step.
 */
import * as Dialog from "@radix-ui/react-dialog";
import { Replace, X } from "lucide-react";
import { useMemo, useState } from "react";
import { Field } from "@/components/Field";
import { useCaptionEditor } from "@/lib/engine";
import { useT } from "@/lib/i18n";
import { useEditorStore } from "@/store/editorStore";

/** How many places are shown, and how many words on each side of one. */
const PLACES = 3;
const CONTEXT = 3;

export function ReplaceWordsDialog() {
  const t = useT();
  const editor = useCaptionEditor();
  const transcript = useEditorStore((s) => s.transcript);
  const replaceTranscript = useEditorStore((s) => s.replaceTranscript);
  const [open, setOpen] = useState(false);
  const [find, setFind] = useState("");
  const [replacement, setReplacement] = useState("");
  const [replaced, setReplaced] = useState<number | null>(null);
  const [matchCase, setMatchCase] = useState(false);

  // What replacing would do, worked out as it is typed: the count says what the button will change.
  const outcome = useMemo(() => {
    if (!editor || !transcript || !find.trim()) return null;
    try {
      return editor.replaceWords(transcript, find, replacement, matchCase);
    } catch {
      return null;
    }
  }, [editor, transcript, find, replacement, matchCase]);
  const count = outcome?.count ?? 0;

  // The first few places, each with the words around it, so what will change is seen before it does.
  const places = useMemo(() => {
    if (!outcome || !transcript) return [];
    const words = transcript.segments.flatMap((s) => s.words.map((w) => w.text));
    const size = find.trim().split(/\s+/).length;
    return outcome.at.slice(0, PLACES).map((i) => ({
      at: i,
      before: `${i > CONTEXT ? "… " : ""}${words.slice(Math.max(0, i - CONTEXT), i).join(" ")}`,
      found: words.slice(i, i + size).join(" "),
      after: `${words.slice(i + size, i + size + CONTEXT).join(" ")}${i + size + CONTEXT < words.length ? " …" : ""}`,
    }));
  }, [outcome, transcript, find]);

  function apply(): void {
    if (!outcome || count === 0) return;
    replaceTranscript(outcome.transcript);
    setReplaced(count);
    setFind("");
    setReplacement("");
  }

  function status(): string {
    if (replaced !== null && !find.trim()) {
      return t("Replaced: {count}. Undo puts them back.", { count: replaced });
    }
    if (!find.trim()) return "";
    if (count === 0) return t("Not in the captions.");
    return replacement.trim()
      ? t("Found: {count}", { count })
      : t("Found: {count}. Replaced with nothing, they are removed.", { count });
  }

  if (!transcript) return null;
  return (
    <Dialog.Root
      open={open}
      onOpenChange={(next) => {
        setOpen(next);
        setReplaced(null);
      }}
    >
      <Dialog.Trigger asChild>
        <button
          type="button"
          data-testid="replace-words-open"
          className="inline-flex items-center gap-1.5 rounded-full bg-muted px-3 py-1.5 text-xs font-semibold text-foreground hover:bg-muted/70"
        >
          <Replace className="h-3.5 w-3.5" aria-hidden />
          {t("Replace words")}
        </button>
      </Dialog.Trigger>
      <Dialog.Portal>
        <Dialog.Overlay className="fixed inset-0 z-50 bg-black/50" />
        <Dialog.Content
          data-testid="replace-words-dialog"
          className="fixed left-1/2 top-1/2 z-50 flex w-[94vw] max-w-md -translate-x-1/2 -translate-y-1/2 flex-col gap-3 rounded-lg border border-border bg-card p-5 shadow-lg focus:outline-hidden"
        >
          <div className="flex items-center justify-between">
            <Dialog.Title className="text-base font-semibold">{t("Replace words")}</Dialog.Title>
            <Dialog.Close
              className="text-muted-foreground hover:text-foreground"
              aria-label={t("Close")}
            >
              <X className="h-4 w-4" />
            </Dialog.Close>
          </div>
          <Dialog.Description className="text-xs text-muted-foreground">
            {t(
              "Every place the words are said, whatever the punctuation around them. Each new word keeps the timing of the one it replaces.",
            )}
          </Dialog.Description>
          <form
            className="flex flex-col gap-3"
            onSubmit={(e) => {
              e.preventDefault();
              apply();
            }}
          >
            <Field
              id="replace-words-find"
              data-testid="replace-words-find"
              label={t("Find")}
              error={null}
              value={find}
              onChange={(e) => {
                setFind(e.target.value);
                setReplaced(null);
              }}
              autoComplete="off"
              spellCheck={false}
            />
            <Field
              id="replace-words-with"
              data-testid="replace-words-with"
              label={t("Replace with")}
              error={null}
              value={replacement}
              onChange={(e) => setReplacement(e.target.value)}
              autoComplete="off"
            />
            <label className="flex items-center gap-2 text-xs font-medium">
              <input
                type="checkbox"
                data-testid="replace-words-match-case"
                checked={matchCase}
                onChange={(e) => setMatchCase(e.target.checked)}
                className="h-4 w-4 accent-primary"
              />
              {t("Match case")}
            </label>
            <p
              data-testid="replace-words-status"
              aria-live="polite"
              className="min-h-4 text-xs text-muted-foreground"
            >
              {status()}
            </p>
            {places.length > 0 && (
              <ul data-testid="replace-words-places" className="flex flex-col gap-1 text-xs">
                {places.map((p) => (
                  <li key={p.at} className="truncate text-muted-foreground">
                    {p.before}{" "}
                    <mark className="rounded-sm bg-primary px-0.5 text-primary-foreground">
                      {p.found}
                    </mark>{" "}
                    {p.after}
                  </li>
                ))}
                {count > PLACES && (
                  <li className="text-muted-foreground">
                    {t("And {count} more", { count: count - PLACES })}
                  </li>
                )}
              </ul>
            )}
            <div className="flex justify-end gap-2">
              <Dialog.Close className="rounded-md border border-border px-3 py-1.5 text-xs hover:bg-accent">
                {t("Done")}
              </Dialog.Close>
              <button
                type="submit"
                data-testid="replace-words-apply"
                disabled={count === 0}
                className="rounded-md bg-primary px-3 py-1.5 text-xs font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-50"
              >
                {t("Replace all")}
              </button>
            </div>
          </form>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
