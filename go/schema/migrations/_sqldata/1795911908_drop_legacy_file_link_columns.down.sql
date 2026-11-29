-- Migration rollback
-- Generated on: 2026-11-29T01:25:08+01:00
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "files" ADD COLUMN "linked_entity_type" text DEFAULT ''::text;
ALTER TABLE "files" ADD COLUMN "linked_entity_id" text DEFAULT ''::text;
ALTER TABLE "files" ADD COLUMN "linked_entity_meta" text DEFAULT ''::text;
CREATE INDEX "files_linked_entity_idx" ON "files" ("linked_entity_type", "linked_entity_id");
CREATE INDEX "files_linked_entity_meta_idx" ON "files" ("linked_entity_type", "linked_entity_id", "linked_entity_meta");
CREATE INDEX "idx_files_tenant_linked_entity" ON "files" ("tenant_id", "linked_entity_type", "linked_entity_id");