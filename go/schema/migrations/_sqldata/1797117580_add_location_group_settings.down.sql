-- Migration rollback
-- Generated on: 2026-12-12T23:19:40Z
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."location_groups" DROP COLUMN "settings";