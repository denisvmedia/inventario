-- Migration generated from schema differences
-- Generated on: 2026-12-17T14:52:42+01:00
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."users" ADD COLUMN "pending_email_verification" BOOLEAN NOT NULL DEFAULT false;