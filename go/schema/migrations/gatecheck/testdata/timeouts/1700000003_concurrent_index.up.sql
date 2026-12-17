-- Migration generated from schema differences
-- Generated on: 2026-12-17T12:00:00Z
-- Direction: UP
-- +ptah no_transaction

CREATE INDEX CONCURRENTLY "widgets_note_idx" ON "widgets" ("note");
