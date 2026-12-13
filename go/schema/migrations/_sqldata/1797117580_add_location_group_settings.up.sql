-- Migration generated from schema differences
-- Generated on: 2026-12-12T23:19:40Z
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."location_groups" ADD COLUMN "settings" JSONB NOT NULL DEFAULT '{}';