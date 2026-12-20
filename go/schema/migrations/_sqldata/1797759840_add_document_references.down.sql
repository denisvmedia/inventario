-- Migration rollback
-- Generated on: 2026-12-20T10:44:00+01:00
-- Direction: DOWN
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

ALTER TABLE "public"."document_reference_links" DROP CONSTRAINT "fk_document_reference_link_reference";
ALTER TABLE "public"."document_references" DROP CONSTRAINT "fk_entity_tenant";
ALTER TABLE "public"."document_references" DROP CONSTRAINT "fk_entity_group";
ALTER TABLE "public"."document_references" DROP CONSTRAINT "fk_entity_created_by";
ALTER TABLE "public"."document_reference_links" DROP CONSTRAINT "fk_entity_tenant";
ALTER TABLE "public"."document_reference_links" DROP CONSTRAINT "fk_entity_group";
ALTER TABLE "public"."document_reference_links" DROP CONSTRAINT "fk_entity_created_by";
DROP INDEX "public"."idx_document_reference_links_entity";
DROP INDEX "public"."idx_document_reference_links_reference_entity";
DROP INDEX "public"."idx_document_reference_links_tenant_group";
DROP INDEX "public"."idx_document_reference_links_uuid";
DROP INDEX "public"."idx_document_references_group_url_key";
DROP INDEX "public"."idx_document_references_tenant_group";
DROP INDEX "public"."idx_document_references_uuid";
DROP POLICY "document_reference_link_background_worker_access" ON "public"."document_reference_links";
DROP POLICY "document_reference_link_isolation" ON "public"."document_reference_links";
DROP POLICY "document_reference_background_worker_access" ON "public"."document_references";
DROP POLICY "document_reference_isolation" ON "public"."document_references";
DROP TABLE "public"."document_reference_links";
DROP TABLE "public"."document_references";