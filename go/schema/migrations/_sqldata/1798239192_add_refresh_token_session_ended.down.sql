-- Migration rollback
-- Generated on: 2026-12-25T23:53:13+01:00
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."backoffice_refresh_tokens" DROP COLUMN "session_ended";
ALTER TABLE "public"."refresh_tokens" DROP COLUMN "session_ended";