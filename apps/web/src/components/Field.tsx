/**
 * A labelled text field of a form and, under it, its error, or its hint while there is none: either
 * is what a screen reader reads as the field's description.
 */
import type { ComponentProps, ReactNode } from "react";
import { inputClass } from "@/lib/ui";

export function Field({
  id,
  label,
  error,
  hint,
  ...input
}: {
  id: string;
  label: ReactNode;
  error: string | null;
  hint?: ReactNode;
} & ComponentProps<"input">) {
  const note = error ? `${id}-error` : hint ? `${id}-hint` : undefined;
  return (
    <div>
      <label htmlFor={id} className="mb-1 block text-sm font-medium">
        {label}
      </label>
      <input
        id={id}
        name={id}
        aria-invalid={error ? true : undefined}
        aria-describedby={note}
        className={inputClass}
        {...input}
      />
      {error ? (
        <p id={`${id}-error`} role="alert" className="mt-1 text-xs text-destructive">
          {error}
        </p>
      ) : (
        hint && (
          <p id={`${id}-hint`} className="mt-1 text-xs text-muted-foreground">
            {hint}
          </p>
        )
      )}
    </div>
  );
}
