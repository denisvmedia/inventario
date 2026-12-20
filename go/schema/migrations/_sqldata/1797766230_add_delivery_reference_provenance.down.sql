-- Migration rollback
-- Generated on: 2026-12-20T12:30:30+01:00
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

DROP INDEX "public"."idx_intake_documents_reference_pending";
ALTER TABLE "public"."intake_documents" DROP COLUMN "source_title";
ALTER TABLE "public"."intake_documents" DROP COLUMN "reference_synced";