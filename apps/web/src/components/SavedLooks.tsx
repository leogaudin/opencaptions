/**
 * The user's own looks, above the built-in presets: the current style saved under a name, to apply
 * again to any video, and removed when no longer wanted. They are kept on the server, with the
 * account, so they follow the user to every browser (and to agents, through the API).
 *
 * A saved look applies as a preset does: where the caption is, its size and how many words a line
 * holds stay the video's.
 */
import { Bookmark } from "lucide-react";
import { type FormEvent, useEffect, useState } from "react";
import { TileStrip } from "@/components/PresetStrip";
import * as api from "@/lib/api";
import { useT } from "@/lib/i18n";
import { useLookPreviews } from "@/lib/presetPreviews";
import { presetMatches } from "@/lib/presets";
import type { SavedLook, StyleConfig } from "@/types";

export function SavedLooks({
  style,
  onPick,
}: {
  style: StyleConfig;
  onPick: (config: StyleConfig) => void;
}) {
  const t = useT();
  const [looks, setLooks] = useState<SavedLook[]>([]);
  const [naming, setNaming] = useState(false);
  const [name, setName] = useState("");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api.listLooks().then(setLooks, () => setError(t("Could not load your presets.")));
  }, [t]);

  const previews = useLookPreviews(
    looks.map((l) => ({ id: l.id, config: l.config })),
    looks.map((l) => l.id).join(),
  );

  async function save(e: FormEvent): Promise<void> {
    e.preventDefault();
    setError(null);
    try {
      const look = await api.saveLook(name.trim(), style);
      setLooks([look, ...looks]);
      setName("");
      setNaming(false);
    } catch {
      setError(t("Could not save the preset."));
    }
  }

  async function remove(id: string): Promise<void> {
    const look = looks.find((l) => l.id === id);
    if (!look || !window.confirm(t("Delete the preset “{name}”?", { name: look.name }))) return;
    await api.deleteLook(id).then(
      () => setLooks(looks.filter((l) => l.id !== id)),
      () => setError(t("Could not delete the preset.")),
    );
  }

  return (
    <section className="mb-4" data-testid="saved-looks">
      <div className="mb-2 flex items-center justify-between gap-2 px-1">
        <h3 className="text-xs font-semibold text-muted-foreground">{t("Your presets")}</h3>
        {!naming && (
          <button
            type="button"
            onClick={() => setNaming(true)}
            data-testid="save-look"
            className="inline-flex items-center gap-1.5 rounded-md border border-border px-2.5 py-1 text-xs font-medium hover:bg-accent"
          >
            <Bookmark className="h-3.5 w-3.5" aria-hidden />
            {t("Save as a preset")}
          </button>
        )}
      </div>

      {naming && (
        <form className="mb-2 flex gap-2 px-1" onSubmit={save}>
          <input
            // biome-ignore lint/a11y/noAutofocus: the field appears because the user asked to name the preset
            autoFocus
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder={t("Name, e.g. My podcast")}
            aria-label={t("Preset name")}
            maxLength={60}
            required
            data-testid="look-name"
            className="min-w-0 flex-1 rounded-md border border-border bg-background px-2 py-1.5 text-sm"
          />
          <button
            type="submit"
            className="rounded-md bg-primary px-3 py-1.5 text-sm font-medium text-primary-foreground hover:bg-primary/90"
          >
            {t("Save")}
          </button>
          <button
            type="button"
            onClick={() => {
              setNaming(false);
              setName("");
            }}
            className="rounded-md border border-border px-3 py-1.5 text-sm hover:bg-accent"
          >
            {t("Cancel")}
          </button>
        </form>
      )}

      {error && (
        <p className="mb-2 px-1 text-xs text-destructive" role="alert">
          {error}
        </p>
      )}

      {looks.length > 0 ? (
        <TileStrip
          testIdPrefix="look"
          tiles={looks.map((l) => ({
            id: l.id,
            label: l.name,
            image: previews?.[l.id],
            swatch: l.config,
          }))}
          activeId={looks.find((l) => presetMatches(l.config, style))?.id}
          onPick={(id) => {
            const look = looks.find((l) => l.id === id);
            if (look) onPick(look.config);
          }}
          remove={{
            onRemove: (id) => void remove(id),
            label: (tile) => t("Delete {name}", { name: tile.label }),
          }}
        />
      ) : (
        !naming && (
          <p className="px-1 text-xs text-muted-foreground">
            {t("Style a caption the way you like, then save it here to use on any video.")}
          </p>
        )
      )}
    </section>
  );
}
