-- Migration generated from schema differences
-- Generated on: 2026-12-25T23:53:13+01:00
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."backoffice_refresh_tokens" ADD COLUMN "session_ended" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "public"."refresh_tokens" ADD COLUMN "session_ended" BOOLEAN NOT NULL DEFAULT false;