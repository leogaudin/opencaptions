/**
 * The editor's timeline, docked full-width under the preview and the style
 * panel: the main surface for working with the captions over time.
 */
import { Timeline } from "@/components/timeline/Timeline";
import { useT } from "@/lib/i18n";
import { useVideo } from "@/lib/playback";
import { zonesFor } from "@/lib/safeZones";
import { useEditorStore } from "@/store/editorStore";

export function TimelineDock() {
  const t = useT();
  const video = useVideo();
  const project = useEditorStore((s) => s.project);
  const transcript = useEditorStore((s) => s.transcript);
  const wordsPerLine = useEditorStore((s) => s.style.words_per_line);
  const offsetMs = useEditorStore((s) => s.captionOffsetMs);
  const editTranscript = useEditorStore((s) => s.editTranscript);
  const canUndo = useEditorStore((s) => s.history.past.length > 0);
  const canRedo = useEditorStore((s) => s.history.future.length > 0);
  const undo = useEditorStore((s) => s.undo);
  const redo = useEditorStore((s) => s.redo);

  if (!project?.video_storage_key || !transcript || transcript.segments.length === 0) {
    return (
      <div className="flex h-full items-center justify-center p-4 text-sm text-muted-foreground">
        {t("Captions appear here once the video is transcribed.")}
      </div>
    );
  }
  return (
    <Timeline
      video={video}
      transcript={transcript}
      offsetMs={offsetMs}
      wordsPerLine={wordsPerLine}
      duration={Math.max(1, project.video_duration ?? transcript.duration)}
      fps={project.video_fps || 30}
      title={project.title}
      onEdit={editTranscript}
      canUndo={canUndo}
      canRedo={canRedo}
      onUndo={undo}
      onRedo={redo}
      vertical={zonesFor((project.video_width ?? 0) / (project.video_height || 1)).length > 0}
    />
  );
}
