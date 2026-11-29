package services

import (
	"context"
	"errors"
	"log/slog"
	"net/url"
	"strings"
	"sync"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// CommodityURLBuilder returns the absolute link to an item's page for mail
// about tenantID, or "" when there is no link to give. The run command passes
// TenantLinks.CommodityURL.
type CommodityURLBuilder func(ctx context.Context, tenantID, groupSlug, commodityID string) string

// GroupURLBuilder returns the absolute link to one page of a group for mail
// about tenantID, or "" when there is no link to give. The run command passes
// one of the TenantLinks.Group*URL methods.
type GroupURLBuilder func(ctx context.Context, tenantID, groupSlug string) string

// TenantLinks gives the base URL of the links in mail sent on behalf of a
// tenant: email verification, password reset, magic link, group invites,
// reminders, the weekly digest and the personal data export email.
//
// A link has to reach the host that serves the tenant, because a link to any
// other host reaches a different tenant or none. The base is, in order:
//
//   - The tenant's own domain, when it has one: the tenant's domain with the
//     scheme of the public URL, at the root of the host and on the default
//     port of the scheme. That is the host CanonicalDomainRedirect in the
//     apiserver sends a browser to, so a click does not go through the
//     redirect.
//   - With a tenant base domain (--tenant-base-domain), the tenant's slug host
//     <slug>.<base domain>, with the scheme and the port of the public URL. The
//     request resolver ignores the port of a host, so whatever port the public
//     URL is served on serves the slug hosts too. The public URL itself is used
//     when it already serves the tenant: the default tenant on the base domain
//     or on www, or the tenant's own slug host. A slug that makes no host
//     serving the tenant (models.TenantSubdomainHost) falls back to the public
//     URL, with a warning in the log once per tenant.
//   - The public URL, for every other tenant.
//
// The host comes only from stored data: the public URL and the tenant base
// domain the operator configured, and the tenant row. tenants.domain is used
// only when models.IsValidTenantDomain accepts it, which is the only shape
// tenant resolution can match a request host against. Slug hosts follow
// models.TenantSlugFromHost, the rule the request resolver applies, so slug
// resolution maps a link host back to the tenant it was built for. Nothing
// here reads a request, so neither the Host header nor a forwarding header can
// change a link, and an email sent by a worker gets the same link as one sent
// while serving a request.
//
// Back-office links and the OAuth redirect URIs do not go through here: they
// stay on the configured public address.
type TenantLinks struct {
	// publicURL is --public-url as configured, trimmed.
	publicURL string
	// scheme is the lowercased scheme of publicURL, or "" when publicURL is
	// not an absolute http(s) URL. Without it no tenant domain or slug host is
	// used.
	scheme string
	// publicHost is the host of publicURL, port included.
	publicHost string
	// slugHostPort is ":<port>" when publicURL names a port other than the
	// default of its scheme, and "" otherwise. Slug hosts keep it.
	slugHostPort string
	// baseDomain is the tenant base domain, normalized, or "" when slug hosts
	// are off.
	baseDomain string
	tenants    registry.TenantRegistry
	// slugWarned records the tenant ID and slug pairs whose slug gave no host,
	// so the warning is logged once rather than for every link of every email.
	slugWarned sync.Map
}

// defaultPorts are the ports a URL of each scheme leaves out.
var defaultPorts = map[string]string{"http": "80", "https": "443"}

// NewTenantLinks returns the resolver for publicURL (--public-url) and
// tenantBaseDomain (--tenant-base-domain, the base domain the request resolver
// was given), reading the tenants from tenants. A nil registry, an empty
// public URL or one that is not an absolute http(s) URL turns tenant domains
// and slug hosts off, and every link gets the public URL as it is. An empty
// tenantBaseDomain turns slug hosts off.
func NewTenantLinks(publicURL, tenantBaseDomain string, tenants registry.TenantRegistry) *TenantLinks {
	l := &TenantLinks{
		publicURL:  strings.TrimSpace(publicURL),
		baseDomain: models.NormalizeTenantHost(tenantBaseDomain),
		tenants:    tenants,
	}
	if u, err := url.Parse(l.publicURL); err == nil && u.Host != "" {
		if scheme := strings.ToLower(u.Scheme); scheme == "http" || scheme == "https" {
			l.scheme = scheme
			l.publicHost = u.Host
			if port := u.Port(); port != "" && port != defaultPorts[scheme] {
				l.slugHostPort = ":" + port
			}
		}
	}
	return l
}

// PublicURL returns the configured public URL, trimmed.
func (l *TenantLinks) PublicURL() string {
	if l == nil {
		return ""
	}
	return l.publicURL
}

// BaseFor returns the link base for tenant: "<scheme>://<domain>" when the
// tenant has a domain that tenant resolution serves, its slug host under the
// tenant base domain when one is configured, otherwise the public URL. It
// returns "" when no public URL is configured.
func (l *TenantLinks) BaseFor(ctx context.Context, tenant *models.Tenant) string {
	if l == nil {
		return ""
	}
	if l.scheme == "" || tenant == nil {
		return l.publicURL
	}
	if tenant.Domain != nil && models.IsValidTenantDomain(*tenant.Domain) {
		return l.scheme + "://" + *tenant.Domain
	}
	if l.baseDomain == "" || models.TenantServedOnHost(tenant, l.publicHost, l.baseDomain) {
		return l.publicURL
	}
	if host, ok := models.TenantSubdomainHost(tenant, l.baseDomain); ok {
		return l.scheme + "://" + host + l.slugHostPort
	}
	if _, warned := l.slugWarned.LoadOrStore(tenant.ID+"\x00"+tenant.Slug, struct{}{}); !warned {
		slog.WarnContext(ctx, "The tenant slug makes no host under the tenant base domain that serves the tenant; its email links use the public URL",
			"tenant_id", tenant.ID, "tenant_slug", tenant.Slug, "base_domain", l.baseDomain)
	}
	return l.publicURL
}

// Base returns the link base for the tenant with id tenantID, read from the
// tenant registry. A tenant that cannot be read gets the public URL: the email
// still goes out, with the link it would have had without a domain. It returns
// "" when no public URL is configured.
func (l *TenantLinks) Base(ctx context.Context, tenantID string) string {
	if l == nil {
		return ""
	}
	if l.scheme == "" || l.tenants == nil || tenantID == "" {
		return l.publicURL
	}
	tenant, err := l.tenants.Get(ctx, tenantID)
	if err != nil {
		if !errors.Is(err, registry.ErrNotFound) {
			slog.WarnContext(ctx, "Failed to read the tenant for an email link; the link uses the public URL",
				"tenant_id", tenantID, "error", err)
		}
		return l.publicURL
	}
	return l.BaseFor(ctx, tenant)
}

// CommodityURL returns the link to an item's page. It is a CommodityURLBuilder.
func (l *TenantLinks) CommodityURL(ctx context.Context, tenantID, groupSlug, commodityID string) string {
	if groupSlug == "" || commodityID == "" {
		return ""
	}
	return l.join(ctx, tenantID, "/g/"+groupSlug+"/commodities/"+commodityID)
}

// GroupURL returns the link to a group's start page. It is a GroupURLBuilder.
func (l *TenantLinks) GroupURL(ctx context.Context, tenantID, groupSlug string) string {
	return l.groupPage(ctx, tenantID, groupSlug, "")
}

// GroupFilesURL returns the link to a group's files. It is a GroupURLBuilder.
func (l *TenantLinks) GroupFilesURL(ctx context.Context, tenantID, groupSlug string) string {
	return l.groupPage(ctx, tenantID, groupSlug, "/files")
}

// GroupSettingsURL returns the link to a group's settings. It is a
// GroupURLBuilder.
func (l *TenantLinks) GroupSettingsURL(ctx context.Context, tenantID, groupSlug string) string {
	return l.groupPage(ctx, tenantID, groupSlug, "/settings")
}

// GroupNotificationSettingsURL returns the link to a group's notification
// settings. It is a GroupURLBuilder.
func (l *TenantLinks) GroupNotificationSettingsURL(ctx context.Context, tenantID, groupSlug string) string {
	return l.groupPage(ctx, tenantID, groupSlug, "/settings/notifications")
}

func (l *TenantLinks) groupPage(ctx context.Context, tenantID, groupSlug, page string) string {
	if groupSlug == "" {
		return ""
	}
	return l.join(ctx, tenantID, "/g/"+groupSlug+page)
}

// join appends path to the tenant's link base, or returns "" when there is no
// base to append it to.
func (l *TenantLinks) join(ctx context.Context, tenantID, path string) string {
	base := strings.TrimRight(l.Base(ctx, tenantID), "/")
	if base == "" {
		return ""
	}
	return base + path
}
