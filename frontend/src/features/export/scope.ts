// What a backup of each scope the wizard offers holds, and the description
// the server gives one created with a blank description. Kept in step with
// the exporter (go/backup/export/inb_builder.go: drafts and standalone files
// ride along with whole-group exports only) and with exportTypeLabel and
// defaultExportDescription in go/backup/export/userinput.go.

export type WizardExportType = "full_database" | "selected_items"

// The server writes the default description in English whatever language
// the reader uses, so the example in the wizard shows the same text.
const SERVER_SCOPE_LABELS: Record<WizardExportType, string> = {
  full_database: "Full group backup",
  selected_items: "Selected items",
}

// Docs page and heading that list what each scope holds.
export const BACKUP_SCOPE_DOCS = { page: "backup-and-restore", anchor: "what-a-backup-includes" }

// includesDraftsAndStandaloneFiles reports whether a backup of this scope
// holds the drafts of new items and the files attached to nothing. A
// selection has no parent that could bring them along.
export function includesDraftsAndStandaloneFiles(type: WizardExportType): boolean {
  return type === "full_database"
}

function pad(n: number): string {
  return String(n).padStart(2, "0")
}

// defaultDescriptionExample predicts the description the server gives an
// export created at `now` with a blank description:
// "Backup · {group} · {scope} · {YYYY-MM-DD HH:mm} UTC".
export function defaultDescriptionExample(
  groupName: string,
  type: WizardExportType,
  now: Date = new Date()
): string {
  const stamp =
    `${now.getUTCFullYear()}-${pad(now.getUTCMonth() + 1)}-${pad(now.getUTCDate())} ` +
    `${pad(now.getUTCHours())}:${pad(now.getUTCMinutes())} UTC`
  return ["Backup", groupName.trim(), SERVER_SCOPE_LABELS[type], stamp]
    .filter((part) => part !== "")
    .join(" · ")
}
