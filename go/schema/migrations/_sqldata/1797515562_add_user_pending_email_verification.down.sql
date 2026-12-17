-- Migration rollback
-- Generated on: 2026-12-17T14:52:42+01:00
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."users" DROP COLUMN "pending_email_verification";