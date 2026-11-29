package models

import "strings"

// maxHostLabelLength is the longest label a hostname may have (RFC 1035).
const maxHostLabelLength = 63

// NormalizeTenantHost reduces a host to the name a tenant is keyed by:
// lowercase, no port, no trailing dot. All three are legal in a Host header
// and none of them changes which host is meant, so comparing without
// normalizing rejects requests that should have resolved.
func NormalizeTenantHost(host string) string {
	if idx := strings.Index(host, ":"); idx != -1 {
		host = host[:idx]
	}
	return strings.ToLower(strings.TrimSuffix(host, "."))
}

// TenantSlugFromHost returns the tenant slug that host names under the
// subdomain-per-tenant scheme of baseDomain (--tenant-base-domain). Both are
// normalized with NormalizeTenantHost first, so a port on host is ignored.
//
// It is the slug rule of the request resolver, and the email links build
// their hosts against the same rule (TenantSubdomainHost), so the two cannot
// disagree about which tenant a host serves.
//
//   - <slug>.<baseDomain> names slug: everything before the base domain.
//   - baseDomain itself and www.<baseDomain> name no slug. slug is "" and ok is
//     true; the request is served the default tenant.
//   - Every other host is outside the scheme, and ok is false. So is every
//     host when baseDomain is empty.
func TenantSlugFromHost(host, baseDomain string) (slug string, ok bool) {
	host = NormalizeTenantHost(host)
	baseDomain = NormalizeTenantHost(baseDomain)
	if baseDomain == "" {
		return "", false
	}
	if host == baseDomain {
		return "", true
	}
	slug, found := strings.CutSuffix(host, "."+baseDomain)
	if !found {
		return "", false
	}
	if slug == "" || slug == "www" {
		return "", true
	}
	return slug, true
}

// TenantServedOnHost reports whether slug resolution under baseDomain serves
// tenant on host: host names the tenant's slug, or names no slug and the
// tenant is the default one.
//
// It covers slug resolution only. A host that is some tenant's own domain is
// matched before any slug. The back office refuses a custom domain at or under
// the base domain for that reason; the CLI does not know the base domain, and
// a domain it writes there takes the slug host over for every request.
func TenantServedOnHost(tenant *Tenant, host, baseDomain string) bool {
	if tenant == nil {
		return false
	}
	slug, ok := TenantSlugFromHost(host, baseDomain)
	if !ok {
		return false
	}
	if slug == "" {
		return tenant.IsDefault
	}
	return slug == tenant.Slug
}

// TenantSubdomainHost returns <slug>.<baseDomain>, the host that serves tenant
// under the subdomain-per-tenant scheme, or ok=false when the tenant has none.
//
// The slug has to be one hostname label, the host has to be a hostname
// IsValidTenantDomain accepts, and TenantServedOnHost has to map the host back
// to the tenant. So a slug in uppercase, one with a leading or trailing hyphen
// or a dot, or one longer than a label can be gets no host. Neither does the
// slug "www" of a tenant that is not the default one, because www.<baseDomain>
// serves the default tenant.
func TenantSubdomainHost(tenant *Tenant, baseDomain string) (host string, ok bool) {
	baseDomain = NormalizeTenantHost(baseDomain)
	if tenant == nil || baseDomain == "" {
		return "", false
	}
	slug := tenant.Slug
	if slug == "" || len(slug) > maxHostLabelLength || strings.Contains(slug, ".") {
		return "", false
	}
	host = slug + "." + baseDomain
	if !IsValidTenantDomain(host) || !TenantServedOnHost(tenant, host, baseDomain) {
		return "", false
	}
	return host, true
}
