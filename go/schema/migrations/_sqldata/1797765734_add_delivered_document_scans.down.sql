-- Migration rollback
-- Generated on: 2026-12-20T12:22:14+01:00
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

DROP INDEX "public"."idx_intake_documents_scan_drafts";
DROP INDEX "public"."idx_intake_documents_scan_items";
ALTER TABLE "public"."intake_documents" DROP COLUMN "scanned";
ALTER TABLE "public"."intake_documents" DROP COLUMN "scan_draft_ids";
ALTER TABLE "public"."intake_documents" DROP COLUMN "scan_commodity_ids";
ALTER TABLE "public"."intake_sessions" DROP COLUMN "source_name";
ALTER TABLE "public"."intake_sources" DROP COLUMN "delivered_fields";