-- Migration generated from schema differences
-- Generated on: 2026-12-20T12:22:14+01:00
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."intake_documents" ADD COLUMN "scanned" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "public"."intake_documents" ADD COLUMN "scan_draft_ids" JSONB;
ALTER TABLE "public"."intake_documents" ADD COLUMN "scan_commodity_ids" JSONB;
ALTER TABLE "public"."intake_sessions" ADD COLUMN "source_name" TEXT NOT NULL DEFAULT '';
ALTER TABLE "public"."intake_sources" ADD COLUMN "delivered_fields" JSONB;
CREATE INDEX "idx_intake_documents_scan_drafts" ON "public"."intake_documents" USING GIN ("scan_draft_ids");
CREATE INDEX "idx_intake_documents_scan_items" ON "public"."intake_documents" USING GIN ("scan_commodity_ids");