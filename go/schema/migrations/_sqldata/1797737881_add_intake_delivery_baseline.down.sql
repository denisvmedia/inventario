-- Migration rollback
-- Generated on: 2026-12-20T04:38:01+01:00
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."intake_documents" DROP COLUMN "draft_revision";
ALTER TABLE "public"."intake_documents" DROP COLUMN "file_metadata";