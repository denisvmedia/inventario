package services

import (
	"context"
	"errors"
	"log/slog"
	"net/url"
	"strings"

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
// A tenant with its own domain is served on that domain, and a link to any
// other host reaches a different tenant or none. Its links therefore use the
// tenant's domain with the scheme of the public URL, at the root of the host
// and on the default port of the scheme: the host CanonicalDomainRedirect in
// the apiserver sends a browser to, so a click does not go through the
// redirect. Every other tenant gets the public URL.
//
// The host comes only from stored data: the public URL the operator configured,
// or tenants.domain when models.IsValidTenantDomain accepts it, which is the
// only shape tenant resolution can match a request host against. Nothing here
// reads a request, so neither the Host header nor a forwarding header can
// change a link, and an email sent by a worker gets the same link as one sent
// while serving a request.
//
// Back-office links and the OAuth redirect URIs do not go through here: they
// stay on the configured public address.
type TenantLinks struct {
	// publicURL is --public-url as configured, trimmed.
	publicURL string
	// scheme is the lowercased scheme of publicURL, or "" when publicURL is
	// not an absolute http(s) URL. Without it no tenant domain is used.
	scheme  string
	tenants registry.TenantRegistry
}

// NewTenantLinks returns the resolver for publicURL (--public-url), reading
// tenant domains from tenants. A nil registry, an empty public URL or one that
// is not an absolute http(s) URL turns the tenant domains off, and every link
// gets the public URL as it is.
func NewTenantLinks(publicURL string, tenants registry.TenantRegistry) *TenantLinks {
	l := &TenantLinks{publicURL: strings.TrimSpace(publicURL), tenants: tenants}
	if u, err := url.Parse(l.publicURL); err == nil && u.Host != "" {
		if scheme := strings.ToLower(u.Scheme); scheme == "http" || scheme == "https" {
			l.scheme = scheme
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
// tenant has a domain that tenant resolution serves, otherwise the public URL.
// It returns "" when no public URL is configured.
func (l *TenantLinks) BaseFor(tenant *models.Tenant) string {
	if l == nil {
		return ""
	}
	if l.scheme != "" && tenant != nil && tenant.Domain != nil && models.IsValidTenantDomain(*tenant.Domain) {
		return l.scheme + "://" + *tenant.Domain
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
	return l.BaseFor(tenant)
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
