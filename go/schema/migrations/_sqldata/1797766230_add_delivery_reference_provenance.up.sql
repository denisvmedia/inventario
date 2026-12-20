-- Migration generated from schema differences
-- Generated on: 2026-12-20T12:30:30+01:00
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."intake_documents" ADD COLUMN "source_title" TEXT NOT NULL DEFAULT '';
ALTER TABLE "public"."intake_documents" ADD COLUMN "reference_synced" BOOLEAN NOT NULL DEFAULT false;
CREATE INDEX "idx_intake_documents_reference_pending" ON "public"."intake_documents" ("id") WHERE NOT reference_synced AND source_url <> '';