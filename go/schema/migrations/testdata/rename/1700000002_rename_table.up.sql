-- The previous release's pods still query "widgets" during a rolling upgrade.
ALTER TABLE "widgets" RENAME TO "gadgets";
