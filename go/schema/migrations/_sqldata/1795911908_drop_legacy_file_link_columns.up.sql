-- Migration generated from schema differences
-- Generated on: 2026-11-29T01:25:08+01:00
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

DROP INDEX "files_linked_entity_idx";
DROP INDEX "files_linked_entity_meta_idx";
DROP INDEX "idx_files_tenant_linked_entity";
ALTER TABLE "files" DROP COLUMN "linked_entity_type";
ALTER TABLE "files" DROP COLUMN "linked_entity_id";
ALTER TABLE "files" DROP COLUMN "linked_entity_meta";