/**
 * A button that picks a subtitle file (SRT or WebVTT): what a new project and the Re-transcribe dialog offer
 * in place of transcribing.
 */
import { Captions } from "lucide-react";
import { useRef } from "react";
import { SUBTITLE_FILES } from "@/lib/subtitles";

export function SubtitleFileButton({
  label,
  onPick,
  disabled,
  testId,
}: {
  label: string;
  onPick: (file: File) => void;
  disabled?: boolean;
  testId: string;
}) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <input
        ref={input}
        type="file"
        accept={SUBTITLE_FILES}
        hidden
        data-testid={testId}
        onChange={(e) => {
          const file = e.target.files?.[0];
          // Cleared, so picking the same file again is a change too.
          e.target.value = "";
          if (file) onPick(file);
        }}
      />
      <button
        type="button"
        disabled={disabled}
        onClick={() => input.current?.click()}
        className="inline-flex items-center gap-1.5 rounded-md border border-border px-3 py-1.5 text-xs hover:bg-accent disabled:opacity-50"
      >
        <Captions className="h-3.5 w-3.5" aria-hidden />
        {label}
      </button>
    </>
  );
}
