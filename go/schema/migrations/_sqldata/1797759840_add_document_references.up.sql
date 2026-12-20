-- Migration generated from schema differences
-- Generated on: 2026-12-20T10:44:00+01:00
-- Direction: UP
-- +ptah lock_timeout=3s
-- +ptah statement_timeout=30s

CREATE TABLE "public"."document_references" (
  "url" TEXT NOT NULL,
  "url_key" TEXT NOT NULL,
  "title" TEXT NOT NULL,
  "source_system" TEXT NOT NULL DEFAULT '',
  "source_name" TEXT NOT NULL DEFAULT '',
  "external_document_id" TEXT NOT NULL DEFAULT '',
  "created_at" TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "tenant_id" TEXT NOT NULL,
  "group_id" TEXT NOT NULL,
  "created_by_user_id" TEXT NOT NULL,
  "id" TEXT PRIMARY KEY NOT NULL,
  "uuid" TEXT NOT NULL DEFAULT (gen_random_uuid())::text
);
ALTER TABLE "public"."document_references" ENABLE ROW LEVEL SECURITY;
CREATE TABLE "public"."document_reference_links" (
  "reference_id" TEXT NOT NULL,
  "entity_type" TEXT NOT NULL,
  "entity_id" TEXT NOT NULL,
  "created_at" TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "tenant_id" TEXT NOT NULL,
  "group_id" TEXT NOT NULL,
  "created_by_user_id" TEXT NOT NULL,
  "id" TEXT PRIMARY KEY NOT NULL,
  "uuid" TEXT NOT NULL DEFAULT (gen_random_uuid())::text
);
ALTER TABLE "public"."document_reference_links" ENABLE ROW LEVEL SECURITY;
CREATE POLICY "document_reference_link_background_worker_access" ON "public"."document_reference_links" FOR ALL TO "inventario_background_worker"
    USING (true)
    WITH CHECK (true);
CREATE POLICY "document_reference_link_isolation" ON "public"."document_reference_links" FOR ALL TO "inventario_app"
    USING (tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != '')
    WITH CHECK (tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != '');
CREATE POLICY "document_reference_background_worker_access" ON "public"."document_references" FOR ALL TO "inventario_background_worker"
    USING (true)
    WITH CHECK (true);
CREATE POLICY "document_reference_isolation" ON "public"."document_references" FOR ALL TO "inventario_app"
    USING (tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != '')
    WITH CHECK (tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != '');
CREATE INDEX "idx_document_reference_links_entity" ON "public"."document_reference_links" ("entity_type", "entity_id");
CREATE UNIQUE INDEX "idx_document_reference_links_reference_entity" ON "public"."document_reference_links" ("reference_id", "entity_type", "entity_id");
CREATE INDEX "idx_document_reference_links_tenant_group" ON "public"."document_reference_links" ("tenant_id", "group_id");
CREATE UNIQUE INDEX "idx_document_reference_links_uuid" ON "public"."document_reference_links" ("uuid");
CREATE UNIQUE INDEX "idx_document_references_group_url_key" ON "public"."document_references" ("group_id", "url_key");
CREATE INDEX "idx_document_references_tenant_group" ON "public"."document_references" ("tenant_id", "group_id");
CREATE UNIQUE INDEX "idx_document_references_uuid" ON "public"."document_references" ("uuid");
ALTER TABLE "public"."document_references" ADD CONSTRAINT "fk_entity_tenant" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id");
ALTER TABLE "public"."document_references" ADD CONSTRAINT "fk_entity_group" FOREIGN KEY ("group_id") REFERENCES "public"."location_groups"("id");
ALTER TABLE "public"."document_references" ADD CONSTRAINT "fk_entity_created_by" FOREIGN KEY ("created_by_user_id") REFERENCES "public"."users"("id");
ALTER TABLE "public"."document_reference_links" ADD CONSTRAINT "fk_document_reference_link_reference" FOREIGN KEY ("reference_id") REFERENCES "public"."document_references"("id") ON DELETE CASCADE;
ALTER TABLE "public"."document_reference_links" ADD CONSTRAINT "fk_entity_tenant" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id");
ALTER TABLE "public"."document_reference_links" ADD CONSTRAINT "fk_entity_group" FOREIGN KEY ("group_id") REFERENCES "public"."location_groups"("id");
ALTER TABLE "public"."document_reference_links" ADD CONSTRAINT "fk_entity_created_by" FOREIGN KEY ("created_by_user_id") REFERENCES "public"."users"("id");