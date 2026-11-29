package services_test

import (
	"context"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// The worker emails are sent with no request at all: the link base has to
// come from the tenant row of the group or user the email is about.

const workerLinksPublicURL = "https://inv.example"

// workerLinkCases are the two tenants every worker email is checked for: one
// served on its own domain and one served on the public URL.
var workerLinkCases = []struct {
	name     string
	domain   *string
	wantBase string
}{
	{name: "a tenant with its own domain", domain: new("inventory.acme.test"), wantBase: "https://inventory.acme.test"},
	{name: "a tenant without a domain", wantBase: workerLinksPublicURL},
}

func setTenantDomain(c *qt.C, fs *registry.FactorySet, tenantID string, domain *string) {
	c.Helper()
	tenant, err := fs.TenantRegistry.Get(context.Background(), tenantID)
	c.Assert(err, qt.IsNil)
	tenant.Domain = domain
	_, err = fs.TenantRegistry.Update(context.Background(), *tenant)
	c.Assert(err, qt.IsNil)
}

func TestWarrantyReminderService_LinksOnTheTenantsLinkBase(t *testing.T) {
	now := time.Date(2026, 5, 6, 12, 0, 0, 0, time.UTC)
	expires := models.Date(now.AddDate(0, 0, 30).Format(time.DateOnly))
	for _, tt := range workerLinkCases {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newSectionReminderEnv(c, &expires)
			setTenantDomain(c, env.fs, env.group.TenantID, tt.domain)
			links := services.NewTenantLinks(workerLinksPublicURL, "", env.fs.TenantRegistry)
			email := &recordingEmailService{}
			svc := services.NewWarrantyReminderService(env.fs, email, links.CommodityURL)

			_, err := svc.RemindOnce(context.Background(), now)
			c.Assert(err, qt.IsNil)
			calls := email.snapshot()
			c.Assert(calls, qt.HasLen, 1)
			c.Assert(calls[0].commodityURL, qt.Equals, tt.wantBase+"/g/"+env.group.Slug+"/commodities/"+env.commodity.ID)
		})
	}
}

func TestMaintenanceReminderService_LinksOnTheTenantsLinkBase(t *testing.T) {
	now := time.Date(2026, 5, 17, 12, 0, 0, 0, time.UTC)
	for _, tt := range workerLinkCases {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newSectionReminderEnv(c, nil)
			_, err := env.regSet.MaintenanceScheduleRegistry.Create(env.ctx, models.MaintenanceSchedule{
				CommodityID:  env.commodity.ID,
				Title:        "Clean the filter",
				IntervalDays: 90,
				NextDueAt:    dateOffset(now, 7),
				Enabled:      true,
			})
			c.Assert(err, qt.IsNil)
			setTenantDomain(c, env.fs, env.group.TenantID, tt.domain)
			links := services.NewTenantLinks(workerLinksPublicURL, "", env.fs.TenantRegistry)
			email := &recordingMaintenanceEmailService{}
			svc := services.NewMaintenanceReminderService(env.fs, email, links.CommodityURL)

			_, err = svc.RemindOnce(context.Background(), now)
			c.Assert(err, qt.IsNil)
			calls := email.snapshot()
			c.Assert(calls, qt.HasLen, 1)
			c.Assert(calls[0].commodityURL, qt.Equals, tt.wantBase+"/g/"+env.group.Slug+"/commodities/"+env.commodity.ID)
		})
	}
}

func TestLoanReminderService_LinksOnTheTenantsLinkBase(t *testing.T) {
	now := time.Date(2026, 5, 17, 12, 0, 0, 0, time.UTC)
	dueDate := models.Date("2026-05-17")
	for _, tt := range workerLinkCases {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newSectionReminderEnv(c, nil)
			_, err := env.regSet.CommodityLoanRegistry.Create(env.ctx, models.CommodityLoan{
				CommodityID:  env.commodity.ID,
				BorrowerName: "Pavel",
				LentAt:       "2026-05-10",
				DueBackAt:    models.PDate(&dueDate),
			})
			c.Assert(err, qt.IsNil)
			setTenantDomain(c, env.fs, env.group.TenantID, tt.domain)
			links := services.NewTenantLinks(workerLinksPublicURL, "", env.fs.TenantRegistry)
			email := &recordingLoanEmailService{}
			svc := services.NewLoanReminderService(env.fs, email, links.CommodityURL)

			_, err = svc.RemindOnce(context.Background(), now)
			c.Assert(err, qt.IsNil)
			calls := email.snapshot()
			c.Assert(calls, qt.HasLen, 1)
			c.Assert(calls[0].commodityURL, qt.Equals, tt.wantBase+"/g/"+env.group.Slug+"/commodities/"+env.commodity.ID)
		})
	}
}

func TestItemReminderService_LinksOnTheTenantsLinkBase(t *testing.T) {
	now := time.Date(2026, 11, 25, 9, 0, 0, 0, time.UTC)
	for _, tt := range workerLinkCases {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newItemReminderEnv(c)
			env.addReminder(c, models.CommodityReminder{
				DueOn:            dateOffset(now, 10),
				RemindDaysBefore: models.ValuerSlice[int]{30},
			})
			setTenantDomain(c, env.fs, env.group.TenantID, tt.domain)
			links := services.NewTenantLinks(workerLinksPublicURL, "", env.fs.TenantRegistry)
			email := newRecordingItemReminderEmail()
			svc := services.NewItemReminderService(env.fs, email, links.CommodityURL)

			_, err := svc.RemindOnce(context.Background(), now)
			c.Assert(err, qt.IsNil)
			calls := email.snapshot()
			c.Assert(calls, qt.HasLen, 1)
			c.Assert(calls[0].url, qt.Equals, tt.wantBase+"/g/"+env.group.Slug+"/commodities/"+env.commodity.ID)
		})
	}
}

func TestStorageQuotaReminderService_LinksOnTheTenantsLinkBase(t *testing.T) {
	for _, tt := range workerLinkCases {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			f := newStorageQuotaFixture(c)
			f.addFileBytes(c, 95)
			setTenantDomain(c, f.factorySet, f.tenantID, tt.domain)
			links := services.NewTenantLinks(workerLinksPublicURL, "", f.factorySet.TenantRegistry)
			email := &recordingStorageQuotaEmailService{}
			svc := services.NewStorageQuotaReminderService(f.factorySet, email, links.GroupFilesURL, links.GroupSettingsURL).
				WithQuotaBytesFor(func(string) int64 { return f.testQuotaBytes })

			_, err := svc.RemindOnce(context.Background(), time.Now().UTC())
			c.Assert(err, qt.IsNil)
			calls := email.snapshot()
			c.Assert(calls, qt.HasLen, 1)
			c.Assert(calls[0].filesURL, qt.Equals, tt.wantBase+"/g/"+f.groupSlug+"/files")
			c.Assert(calls[0].settingsURL, qt.Equals, tt.wantBase+"/g/"+f.groupSlug+"/settings")
		})
	}
}

func TestWeeklyDigestService_LinksOnTheTenantsLinkBase(t *testing.T) {
	for _, tt := range workerLinkCases {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			f := newDigestFixture(c)
			household := f.addGroup(c, "Household")
			soon := models.Date(f.sentAt.AddDate(0, 0, 10).Format(time.DateOnly))
			drill := f.addCommodity(c, household, "Drill", &soon)
			f.addEvent(c, household, drill.ID, models.CommodityEventKindCreated, f.window.Start.Add(time.Hour))
			setTenantDomain(c, f.factorySet, f.tenantID, tt.domain)
			links := services.NewTenantLinks(workerLinksPublicURL, "", f.factorySet.TenantRegistry)
			email := &recordingDigestEmailService{}
			svc := services.NewWeeklyDigestService(f.factorySet, email,
				links.GroupURL, links.GroupNotificationSettingsURL, links.CommodityURL)

			_, err := svc.SendOnce(context.Background(), f.sentAt)
			c.Assert(err, qt.IsNil)
			sends := email.recorded()
			c.Assert(sends, qt.HasLen, 1)
			digest := sends[0].digest
			c.Assert(digest.URL, qt.Equals, tt.wantBase+"/g/"+household.Slug)
			c.Assert(digest.SettingsURL, qt.Equals, tt.wantBase+"/g/"+household.Slug+"/settings/notifications")
			c.Assert(digest.Upcoming, qt.HasLen, 1)
			c.Assert(digest.Upcoming[0].URL, qt.Equals, tt.wantBase+"/g/"+household.Slug+"/commodities/"+drill.ID)
		})
	}
}

// exportReadyURLRecorder records the link of each export-ready email.
type exportReadyURLRecorder struct {
	services.StubEmailService
	mu   sync.Mutex
	urls []string
}

func (r *exportReadyURLRecorder) SendPersonalDataExportReadyEmail(_ context.Context, _, _, settingsURL string, _ time.Time) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.urls = append(r.urls, settingsURL)
	return nil
}

func (r *exportReadyURLRecorder) recorded() []string {
	r.mu.Lock()
	defer r.mu.Unlock()
	return append([]string(nil), r.urls...)
}

func TestPersonalDataExportNotifier_LinksOnTheTenantsLinkBase(t *testing.T) {
	for _, tt := range workerLinkCases {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newItemReminderEnv(c)
			setTenantDomain(c, env.fs, env.user.TenantID, tt.domain)
			email := &exportReadyURLRecorder{}
			notifier := services.NewPersonalDataExportNotifier(email, env.fs.SettingsRegistryFactory, env.fs.TenantRegistry,
				services.NewTenantLinks(workerLinksPublicURL, "", env.fs.TenantRegistry))
			export := &models.PersonalDataExport{ExpiresAt: time.Now().Add(time.Hour)}

			c.Assert(notifier.PersonalDataExportReady(context.Background(), env.user, export), qt.IsNil)
			c.Assert(email.recorded(), qt.DeepEquals, []string{tt.wantBase + services.AccountSettingsPath})
		})
	}
}
