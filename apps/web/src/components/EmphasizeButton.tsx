/**
 * Emphasize key words: the engine marks the word that carries each sentence (`emphasis::auto`), which
 * every look draws larger. One undo step, and a sentence with a word marked by hand is left alone.
 */
import { ALargeSmall } from "lucide-react";
import { useCaptionEditor } from "@/lib/engine";
import { useT } from "@/lib/i18n";
import { useEditorStore } from "@/store/editorStore";

export function EmphasizeButton() {
  const t = useT();
  const editor = useCaptionEditor();
  const transcript = useEditorStore((s) => s.transcript);
  const replaceTranscript = useEditorStore((s) => s.replaceTranscript);
  if (!transcript) return null;
  return (
    <button
      type="button"
      data-testid="emphasize-key-words"
      disabled={!editor}
      title={t("Makes the word that carries each sentence larger. Undo takes it back.")}
      onClick={() => {
        if (editor) replaceTranscript(editor.emphasizeKeyWords(transcript));
      }}
      className="inline-flex items-center gap-1.5 rounded-full bg-muted px-3 py-1.5 text-xs font-semibold text-foreground hover:bg-muted/70 disabled:opacity-50"
    >
      <ALargeSmall className="h-3.5 w-3.5" aria-hidden />
      {t("Emphasize key words")}
    </button>
  );
}
