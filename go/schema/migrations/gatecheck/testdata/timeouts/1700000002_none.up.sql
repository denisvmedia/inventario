-- Migration generated from schema differences
-- Generated on: 2026-12-17T12:00:00Z
-- Direction: UP

CREATE UNIQUE INDEX "tenants_domain_unique_idx" ON "tenants" ("domain") WHERE domain IS NOT NULL;
