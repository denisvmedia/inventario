-- Migration rollback
-- Generated on: 2026-12-17T12:00:00Z
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "widgets" ADD COLUMN "note" TEXT; -- PTAH:NOLINT
