package bootstrap

import (
	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/internal/metrics"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// SystemStatsToBusinessStats exposes the unexported adapter copy to the
// black-box bootstrap_test package so the field mapping can be asserted
// without a database or a running collector. It compiles only under
// `go test`.
func SystemStatsToBusinessStats(s registry.SystemStats) metrics.BusinessStats {
	return systemStatsToBusinessStats(s)
}

// NewTenantLinks exposes the unexported link base wiring of the worker emails
// and the personal data export notifier to the black-box bootstrap_test
// package. It compiles only under `go test`.
func NewTenantLinks(cfg *Config, tenants registry.TenantRegistry) *services.TenantLinks {
	return newTenantLinks(cfg, tenants)
}

// WireTenantBaseDomain exposes the unexported resolver wiring to the black-box
// bootstrap_test package. It compiles only under `go test`.
func WireTenantBaseDomain(cfg *Config, params *apiserver.Params) {
	wireTenantBaseDomain(cfg, params)
}
