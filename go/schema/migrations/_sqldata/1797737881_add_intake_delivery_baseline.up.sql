-- Migration generated from schema differences
-- Generated on: 2026-12-20T04:38:01+01:00
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."intake_documents" ADD COLUMN "draft_revision" INTEGER;
ALTER TABLE "public"."intake_documents" ADD COLUMN "file_metadata" TEXT NOT NULL DEFAULT '';