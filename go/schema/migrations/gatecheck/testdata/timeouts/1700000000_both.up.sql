-- Migration generated from schema differences
-- Generated on: 2026-12-17T12:00:00Z
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

CREATE INDEX "widgets_name_idx" ON "widgets" ("name");
