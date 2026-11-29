package services

import (
	"context"
	"log/slog"
	"strings"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services/notifications"
)

// AccountSettingsPath is the app path of Account settings, where a user
// requests and downloads their personal data export.
const AccountSettingsPath = "/settings?section=account"

// PersonalDataExportNotifier emails a user that the personal data export
// they requested is ready (#2177). The user asked for the email by asking
// for the export, so it is sent whatever their notification settings say,
// in the language of their appearance settings.
//
// A user whose tenant is not active gets no email (tenantGate): they cannot
// sign in, and the download is refused until the tenant is active again. The
// export itself is kept and stays listed in Account settings.
//
// A tenant lookup that fails sends the email anyway. The email goes out once
// and nothing retries it, while the reminder sweeps can retry a row on the
// next tick. Most tenants are active, so a lost email is the likelier harm.
//
// The Account settings link is on the link base of the user's tenant
// (TenantLinks): the tenant's own domain when it has one, its slug host under
// the tenant base domain, the public URL otherwise.
type PersonalDataExportNotifier struct {
	email   EmailService
	prefs   *notifications.Service
	tenants registry.TenantRegistry
	links   *TenantLinks
}

// NewPersonalDataExportNotifier returns a notifier sending through email,
// checking the user's tenant in tenants and linking Account settings on the
// link base links gives for the user's tenant. Nil links give no base, the
// same as an empty public URL.
func NewPersonalDataExportNotifier(email EmailService, settings registry.SettingsRegistryFactory, tenants registry.TenantRegistry, links *TenantLinks) *PersonalDataExportNotifier {
	n := &PersonalDataExportNotifier{email: email, tenants: tenants, links: links}
	if settings != nil {
		n.prefs = notifications.NewService(settings)
	}
	return n
}

// PersonalDataExportReady sends the email.
func (n *PersonalDataExportNotifier) PersonalDataExportReady(ctx context.Context, user *models.User, export *models.PersonalDataExport) error {
	if n.email == nil || user == nil || export == nil {
		return nil
	}
	active, err := newTenantGate(n.tenants).active(ctx, user.TenantID)
	if err != nil {
		slog.ErrorContext(ctx, "Personal data export ready: failed to read the user's tenant, sending the email anyway",
			"user_id", user.ID, "tenant_id", user.TenantID, "export_id", export.ID, "error", err)
		active = true
	}
	if !active {
		slog.InfoContext(ctx, "Personal data export ready, no email: the user's tenant is not active",
			"user_id", user.ID, "tenant_id", user.TenantID, "export_id", export.ID)
		return nil
	}
	if n.prefs != nil {
		ctx = appctx.WithEmailLanguage(ctx, n.prefs.Language(ctx, user))
	}
	settingsURL := strings.TrimRight(n.links.Base(ctx, user.TenantID), "/") + AccountSettingsPath
	return n.email.SendPersonalDataExportReadyEmail(ctx, user.Email, user.Name, settingsURL, export.ExpiresAt)
}
