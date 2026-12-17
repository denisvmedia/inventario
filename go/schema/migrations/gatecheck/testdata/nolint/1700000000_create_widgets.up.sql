-- Migration generated from schema differences
-- Generated on: 2026-12-17T12:00:00Z
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

CREATE TABLE "widgets" ("id" TEXT PRIMARY KEY, "note" TEXT);
