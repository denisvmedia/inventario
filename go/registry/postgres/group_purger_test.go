package postgres_test

import (
	"context"
	"runtime"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/appctx"
	_ "go.5x5.cz/inventario/internal/fileblob" // register file:// driver
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
	"go.5x5.cz/inventario/schema/migrations/migrator"
	"go.5x5.cz/inventario/services"
)

// setupCleanPostgresFactorySet migrates the schema and returns a raw factory
// set with no seeded tenants/users/groups. Used by multi-tenant purge tests
// that need to manage their own fixtures.
func setupCleanPostgresFactorySet(t *testing.T) *registry.FactorySet {
	t.Helper()

	dsn := skipIfNoPostgreSQL(t)
	c := qt.New(t)

	pool, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)

	// Empty the database so fixtures from prior tests don't bleed in.
	migr := migrator.NewWithFallback(dsn, "../../models")
	ctx := context.Background()
	c.Assert(migrateUp(t, ctx, migr, dsn), qt.IsNil)

	sqlxDB := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	return postgres.NewFactorySet(sqlxDB)
}

// newPostgresFileUploadLocation returns a file:// DSN for a temp dir so the
// FileService can open its bucket during purge (a no-op when no files are
// seeded, but the code path must not error out).
func newPostgresFileUploadLocation(c *qt.C) string {
	tempDir := c.TempDir()
	if runtime.GOOS == "windows" {
		return "file:///" + tempDir + "?create_dir=1"
	}
	return "file://" + tempDir + "?create_dir=1"
}

// seedTenantWithPendingGroup creates a tenant + admin user + pending_deletion
// location group + one used invite inside that tenant. Returns the tenant ID,
// user ID, group ID, and the invite's token (useful for audit assertions).
func seedTenantWithPendingGroup(c *qt.C, ctx context.Context, fs *registry.FactorySet, slug, email string) (tenantID, userID, groupID, inviteToken string) {
	c.Helper()

	tenant, err := fs.TenantRegistry.Create(ctx, models.Tenant{
		Name:   "Tenant " + slug,
		Slug:   slug,
		Status: models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)

	user := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenant.ID},
		Email:               email,
		Name:                "Admin " + slug,
		IsActive:            true,
	}
	c.Assert(user.SetPassword("Lantern-Pebble-42"), qt.IsNil)
	createdUser, err := fs.UserRegistry.Create(ctx, user)
	c.Assert(err, qt.IsNil)

	groupSlug, err := models.GenerateGroupSlug()
	c.Assert(err, qt.IsNil)
	group, err := fs.LocationGroupRegistry.Create(ctx, models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenant.ID},
		Name:                "Pending " + slug,
		Slug:                groupSlug,
		Status:              models.LocationGroupStatusPendingDeletion,
		CreatedBy:           createdUser.ID,
		GroupCurrency:       models.Currency("USD"),
	})
	c.Assert(err, qt.IsNil)

	token, err := models.GenerateInviteToken()
	c.Assert(err, qt.IsNil)
	usedAt := time.Now().Add(-1 * time.Hour)
	usedByPtr := createdUser.ID
	_, err = fs.GroupInviteRegistry.Create(ctx, models.GroupInvite{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenant.ID},
		GroupID:             group.ID,
		Token:               token,
		CreatedBy:           createdUser.ID,
		ExpiresAt:           time.Now().Add(24 * time.Hour),
		UsedBy:              &usedByPtr,
		UsedAt:              &usedAt,
	})
	c.Assert(err, qt.IsNil)

	return tenant.ID, createdUser.ID, group.ID, token
}

// TestGroupPurgeService_Postgres_CrossTenantRLSBypass verifies that the
// purge worker can see and delete pending_deletion LocationGroups belonging
// to multiple tenants in a single sweep, AND that the resulting audit rows
// are written across tenant boundaries. Under the inventario_app role the
// tenant-isolation RLS policies on location_groups, group_invites, and
// group_invites_audit would hide rows from foreign tenants; the
// inventario_background_worker role has a bypass policy on each of those
// tables and that is what makes cross-tenant maintenance work. This test
// asserts the bypass end-to-end against a real PostgreSQL schema.
func TestGroupPurgeService_Postgres_CrossTenantRLSBypass(t *testing.T) {
	fs := setupCleanPostgresFactorySet(t)

	c := qt.New(t)
	ctx := context.Background()

	tenantA, _, groupA, _ := seedTenantWithPendingGroup(c, ctx, fs, "tenant-a", "admin@a.example")
	tenantB, _, groupB, _ := seedTenantWithPendingGroup(c, ctx, fs, "tenant-b", "admin@b.example")

	fileSvc := services.NewFileService(fs, newPostgresFileUploadLocation(c))
	svc := services.NewGroupPurgeService(fs, fileSvc)

	purged, failed, err := svc.PurgeOnce(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(purged, qt.Equals, 2)
	c.Assert(failed, qt.Equals, 0)

	// Both pending groups are gone — the service-mode registry ran as the
	// background worker role, which has a USING(true) bypass policy on
	// location_groups, and was therefore able to DELETE rows belonging to
	// foreign tenants in a single transaction sequence.
	_, err = fs.LocationGroupRegistry.Get(ctx, groupA)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound, qt.Commentf("group A should be purged"))
	_, err = fs.LocationGroupRegistry.Get(ctx, groupB)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound, qt.Commentf("group B should be purged"))

	// Audit rows were INSERTed for both tenants — group_invites_audit's
	// bypass policy on inventario_background_worker is what permits a
	// single transaction to write rows tagged with different tenant_ids.
	auditA, err := fs.GroupInviteAuditRegistry.ListByTenant(ctx, tenantA)
	c.Assert(err, qt.IsNil)
	c.Assert(auditA, qt.HasLen, 1)
	c.Assert(auditA[0].OriginalGroupID, qt.Equals, groupA)

	auditB, err := fs.GroupInviteAuditRegistry.ListByTenant(ctx, tenantB)
	c.Assert(err, qt.IsNil)
	c.Assert(auditB, qt.HasLen, 1)
	c.Assert(auditB[0].OriginalGroupID, qt.Equals, groupB)

	// ListByOriginalGroup scoped to tenant A's original group must not leak
	// tenant B's audit row (even though the worker role can see both, the
	// field filter is by original_group_id).
	auditByGroupA, err := fs.GroupInviteAuditRegistry.ListByOriginalGroup(ctx, groupA)
	c.Assert(err, qt.IsNil)
	c.Assert(auditByGroupA, qt.HasLen, 1)
	c.Assert(auditByGroupA[0].TenantID, qt.Equals, tenantA)

	// Invites for both purged groups must be gone (DeleteByGroup ran in
	// service mode, so it reached across both tenants in the same sweep).
	invitesA, err := fs.GroupInviteRegistry.ListActiveByGroup(ctx, groupA)
	c.Assert(err, qt.IsNil)
	c.Assert(invitesA, qt.HasLen, 0)
	invitesB, err := fs.GroupInviteRegistry.ListActiveByGroup(ctx, groupB)
	c.Assert(err, qt.IsNil)
	c.Assert(invitesB, qt.HasLen, 0)
}

// TestGroupPurgeService_Postgres_CleanExpiredInvitesCrossTenant verifies
// the Option 2i sweep reaches across tenants: unused expired invites owned
// by different tenants are all removed in one service-mode DELETE, while
// used invites (which are the domain of the per-group purge audit path)
// and unused non-expired invites are preserved regardless of tenant.
func TestGroupPurgeService_Postgres_CleanExpiredInvitesCrossTenant(t *testing.T) {
	fs := setupCleanPostgresFactorySet(t)

	c := qt.New(t)
	ctx := context.Background()

	// Two separate tenants, each with an ACTIVE group (so the per-group
	// purge path will not touch them) and a mix of invites.
	tenantA := mustCreateTenant(c, ctx, fs, "tenant-a")
	userA := mustCreateUser(c, ctx, fs, tenantA, "admin@a.example")
	groupA := mustCreateActiveGroup(c, ctx, fs, tenantA, userA.ID)

	tenantB := mustCreateTenant(c, ctx, fs, "tenant-b")
	userB := mustCreateUser(c, ctx, fs, tenantB, "admin@b.example")
	groupB := mustCreateActiveGroup(c, ctx, fs, tenantB, userB.ID)

	// Invites to sweep (unused, expired) — one per tenant.
	expiredA := mustCreateInvite(c, ctx, fs, tenantA, groupA, userA.ID, time.Now().Add(-time.Hour), nil, nil)
	expiredB := mustCreateInvite(c, ctx, fs, tenantB, groupB, userB.ID, time.Now().Add(-30*time.Minute), nil, nil)

	// Invite that must survive: unused, non-expired.
	activeInvite := mustCreateInvite(c, ctx, fs, tenantA, groupA, userA.ID, time.Now().Add(24*time.Hour), nil, nil)

	// Invite that must survive: used, expired (audit domain, not sweep).
	usedAt := time.Now().Add(-2 * time.Hour)
	usedBy := userB.ID
	usedInvite := mustCreateInvite(c, ctx, fs, tenantB, groupB, userB.ID, time.Now().Add(-1*time.Hour), &usedBy, &usedAt)

	fileSvc := services.NewFileService(fs, newPostgresFileUploadLocation(c))
	svc := services.NewGroupPurgeService(fs, fileSvc)

	deleted, err := svc.CleanExpiredInvites(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(deleted, qt.Equals, 2)

	_, err = fs.GroupInviteRegistry.Get(ctx, expiredA)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound, qt.Commentf("tenant A expired unused invite should be gone"))
	_, err = fs.GroupInviteRegistry.Get(ctx, expiredB)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound, qt.Commentf("tenant B expired unused invite should be gone"))

	// Survivors.
	_, err = fs.GroupInviteRegistry.Get(ctx, activeInvite)
	c.Assert(err, qt.IsNil)
	_, err = fs.GroupInviteRegistry.Get(ctx, usedInvite)
	c.Assert(err, qt.IsNil)
}

// TestGroupPurger_Postgres_PurgesAllGroupDependents is the #2095 + #2117
// regression: a group carrying every late-added group-scoped dependent
// (tag, currency_migration + audit row, group_notification_pref,
// commodity_loan + commodity, and a file with a thumbnail_generation_job +
// user_concurrency_slot) must be fully cleared by PurgeGroupDependents so the
// subsequent location_groups DELETE succeeds. Before the fix the NO ACTION
// FKs on those tables (and the group-id-less thumbnail chain) left orphan
// rows that blocked the final group delete.
func TestGroupPurger_Postgres_PurgesAllGroupDependents(t *testing.T) {
	c := qt.New(t)

	set, _ := setupTestRegistrySet(t)

	dsn := skipIfNoPostgreSQL(t)
	pool, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)
	dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	fs := postgres.NewFactorySet(dbx)

	user := getTestUser(c, set)

	// Discover the group setupTestRegistrySet created (the only one).
	serviceSet := fs.CreateServiceRegistrySet()
	groups, err := serviceSet.LocationGroupRegistry.List(context.Background())
	c.Assert(err, qt.IsNil)
	c.Assert(groups, qt.HasLen, 1)
	groupID := groups[0].ID
	tenantID := user.TenantID

	ctx := appctx.WithUser(context.Background(), user)
	ctx = appctx.WithGroup(ctx, &models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: groupID},
			TenantID: tenantID,
		},
	})

	// -- seed every late-added group-scoped dependent ----------------------

	// Tag (#2095): commodity-kind tag in the group.
	mustCreateTag(c, set.TagRegistry, ctx, models.TagKindCommodity, "purge-tag")

	// Group notification pref (#2095): service-mode registry, explicit IDs.
	_, err = fs.GroupNotificationPrefRegistry.Upsert(ctx, models.GroupNotificationPref{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenantID},
		GroupID:             groupID,
		UserID:              user.ID,
		Category:            "warranty",
		Enabled:             false,
	})
	c.Assert(err, qt.IsNil)

	// Commodity (with its area+location) + an open loan (#2095).
	areaID := seedTagArea(c, set, ctx)
	commodityID := seedTagCommodity(c, set, ctx, areaID, "Loaned Drill")
	_, err = set.CommodityLoanRegistry.Create(ctx, models.CommodityLoan{
		CommodityID:  commodityID,
		BorrowerName: "Borrower",
		LentAt:       models.Date("2026-05-01"),
	})
	c.Assert(err, qt.IsNil)

	// Item reminder + a send record (#2805). The send's group_id FK is NO
	// ACTION, so the purge must clear it before location_groups.
	reminder, err := set.CommodityReminderRegistry.Create(ctx, models.CommodityReminder{
		CommodityID:      commodityID,
		Title:            "Inspection",
		DueOn:            models.Date("2026-12-01"),
		RemindDaysBefore: models.ValuerSlice[int]{7},
		RepeatUnit:       models.ReminderRepeatNone,
		RepeatInterval:   1,
	})
	c.Assert(err, qt.IsNil)
	_, err = fs.CommodityReminderSendRegistry.CreateOnce(ctx, models.CommodityReminderSend{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{TenantID: tenantID, GroupID: groupID, CreatedByUserID: user.ID},
		ReminderID:               reminder.ID,
		OccurrenceOn:             models.Date("2026-12-01"),
		LeadDays:                 7,
	})
	c.Assert(err, qt.IsNil)

	// Draft (#2812) with a file attached. Its group_id FK is NO ACTION, so
	// the purge must clear it before location_groups.
	drafts, err := fs.CommodityDraftRegistryFactory.CreateUserRegistry(ctx)
	c.Assert(err, qt.IsNil)
	draft, _, err := drafts.CreateOrGet(ctx, models.CommodityDraft{ClientKey: "purge-draft", Values: models.CommodityDraftValues{"name": "Half done"}})
	c.Assert(err, qt.IsNil)
	draftFileID := seedTagFile(c, set, ctx, "draft-photo")
	_, _, err = set.FileRegistry.AddLink(ctx, models.FileLink{FileID: draftFileID, EntityType: models.FileLinkDraft, EntityID: draft.ID, Meta: models.FileLinkMetaImages})
	c.Assert(err, qt.IsNil)

	// Intake session (#2810) holding a file. group_id is NO ACTION on the
	// session, its sources and its candidates.
	intakeFileID := seedTagFile(c, set, ctx, "intake-receipt")
	intake, _, err := set.IntakeRegistry.CreateSession(ctx,
		models.IntakeSession{ClientKey: "purge-intake", Origin: models.IntakeOriginUpload},
		[]registry.IntakeSourceInput{{FileIDs: []string{intakeFileID}}}, 0)
	c.Assert(err, qt.IsNil)

	// Delivered document (#2809). Its group_id FK is NO ACTION.
	delivered, _, err := set.IntakeDocumentRegistry.CreateOrGet(ctx, models.IntakeDocument{
		ExternalSystem: "paperless-ngx", ExternalDocumentID: "purge", PayloadHash: "h",
	})
	c.Assert(err, qt.IsNil)

	// Currency migration + audit row (#2095). The audit row's group_id FK is
	// NO ACTION, so it must be cleared explicitly before currency_migrations.
	migration, err := set.CurrencyMigrationRegistry.Create(ctx, models.CurrencyMigration{
		FromCurrency: "USD",
		ToCurrency:   "EUR",
		ExchangeRate: decimal.NewFromFloat(0.92),
	})
	c.Assert(err, qt.IsNil)
	// WriteAuditRow stamps tenant/group/created_by from the user-aware
	// registry's own scope, so use set (not serviceSet) to land the row in
	// this group.
	_, err = set.CurrencyMigrationRegistry.WriteAuditRow(ctx, models.CurrencyMigrationAuditRow{
		MigrationID: migration.ID,
		CommodityID: &commodityID,
	})
	c.Assert(err, qt.IsNil)

	// File with a thumbnail_generation_job + user_concurrency_slot (#2117).
	// Neither the job nor the slot carries a group_id; both FK with NO ACTION
	// to files/jobs, so the purger must clear them through the file chain
	// before the files DELETE.
	fileID := seedTagFile(c, set, ctx, "thumb-source")
	job, err := set.ThumbnailGenerationJobRegistry.Create(ctx, models.ThumbnailGenerationJob{
		FileID: fileID,
		Status: models.ThumbnailStatusPending,
	})
	c.Assert(err, qt.IsNil)
	_, err = set.UserConcurrencySlotRegistry.Create(ctx, models.UserConcurrencySlot{
		JobID:  job.ID,
		Status: models.SlotStatusActive,
	})
	c.Assert(err, qt.IsNil)

	// Files linked to the area and its location (#2119). The polymorphic link
	// carries no FK, so nothing forces these rows out before the areas /
	// locations DELETEs — the group purge (which sweeps the whole files table
	// for the group) is the backstop for any orphaned area/location
	// attachment, and these fixtures pin that it actually reaches both types.
	areaRow, err := set.AreaRegistry.Get(ctx, areaID)
	c.Assert(err, qt.IsNil)
	areaLinkedFile, err := set.FileRegistry.Create(ctx, models.FileEntity{
		Title:    "area-attachment",
		Type:     models.FileTypeDocument,
		Category: models.FileCategoryDocuments,
		Links:    []models.FileLink{{EntityType: "area", EntityID: areaID, Meta: "images"}},
		File: &models.File{
			Path:         "area-attachment",
			OriginalPath: "area-attachment.pdf",
			Ext:          ".pdf",
			MIMEType:     "application/pdf",
		},
	})
	c.Assert(err, qt.IsNil)
	locationLinkedFile, err := set.FileRegistry.Create(ctx, models.FileEntity{
		Title:    "location-attachment",
		Type:     models.FileTypeDocument,
		Category: models.FileCategoryDocuments,
		Links:    []models.FileLink{{EntityType: "location", EntityID: areaRow.LocationID, Meta: "images"}},
		File: &models.File{
			Path:         "location-attachment",
			OriginalPath: "location-attachment.pdf",
			Ext:          ".pdf",
			MIMEType:     "application/pdf",
		},
	})
	c.Assert(err, qt.IsNil)

	// A shared saved view placed in its creator's sidebar: group_id and the
	// user columns of both rows are NO ACTION.
	_, err = fs.SavedViewRegistryFactory.MustCreateUserRegistry(ctx).CreateChecked(ctx, models.SavedView{
		Name:         "Purged view",
		Icon:         models.SavedViewIconBookmark,
		Entity:       models.SavedViewEntityCommodities,
		Query:        "status=in_use",
		QueryVersion: models.SavedViewQueryVersion,
		Shared:       true,
	}, &registry.SavedViewPlacementPatch{ShowInSidebar: new(true)}, nil)
	c.Assert(err, qt.IsNil)

	// -- purge, then prove the group row can finally be removed -------------

	err = fs.GroupPurger.PurgeGroupDependents(context.Background(), tenantID, groupID)
	c.Assert(err, qt.IsNil)

	// The area- and location-linked file rows (#2119) were purged with the
	// rest of the group's files.
	_, err = set.FileRegistry.Get(ctx, areaLinkedFile.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	_, err = set.FileRegistry.Get(ctx, locationLinkedFile.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	_, err = set.FileRegistry.Get(ctx, draftFileID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	_, err = fs.CommodityDraftRegistryFactory.CreateServiceRegistry().Get(context.Background(), draft.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	_, err = fs.IntakeRegistryFactory.CreateServiceRegistry().Get(context.Background(), intake.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	_, err = fs.IntakeDocumentRegistryFactory.CreateServiceRegistry().Get(context.Background(), delivered.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	_, err = set.FileRegistry.Get(ctx, intakeFileID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	// The final location_groups DELETE is what was blocked before the fix:
	// any orphaned dependent (loan/tag/currency/thumbnail chain) would trip a
	// NO ACTION FK here and fail. It succeeding end-to-end is the regression.
	err = serviceSet.LocationGroupRegistry.Delete(context.Background(), groupID)
	c.Assert(err, qt.IsNil)

	_, err = serviceSet.LocationGroupRegistry.Get(context.Background(), groupID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	// Idempotent: a second purge after the rows are gone is a clean no-op.
	err = fs.GroupPurger.PurgeGroupDependents(context.Background(), tenantID, groupID)
	c.Assert(err, qt.IsNil)
}

// -- small, test-local fixture helpers -------------------------------------

func mustCreateTenant(c *qt.C, ctx context.Context, fs *registry.FactorySet, slug string) string {
	c.Helper()
	t, err := fs.TenantRegistry.Create(ctx, models.Tenant{
		Name:   "Tenant " + slug,
		Slug:   slug,
		Status: models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)
	return t.ID
}

func mustCreateUser(c *qt.C, ctx context.Context, fs *registry.FactorySet, tenantID, email string) *models.User {
	c.Helper()
	u := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenantID},
		Email:               email,
		Name:                "User " + email,
		IsActive:            true,
	}
	c.Assert(u.SetPassword("Lantern-Pebble-42"), qt.IsNil)
	created, err := fs.UserRegistry.Create(ctx, u)
	c.Assert(err, qt.IsNil)
	return created
}

func mustCreateActiveGroup(c *qt.C, ctx context.Context, fs *registry.FactorySet, tenantID, userID string) string {
	c.Helper()
	slug, err := models.GenerateGroupSlug()
	c.Assert(err, qt.IsNil)
	g, err := fs.LocationGroupRegistry.Create(ctx, models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenantID},
		Name:                "Active " + slug,
		Slug:                slug,
		Status:              models.LocationGroupStatusActive,
		CreatedBy:           userID,
		GroupCurrency:       models.Currency("USD"),
	})
	c.Assert(err, qt.IsNil)
	return g.ID
}

func mustCreateInvite(c *qt.C, ctx context.Context, fs *registry.FactorySet, tenantID, groupID, createdBy string, expiresAt time.Time, usedBy *string, usedAt *time.Time) string {
	c.Helper()
	token, err := models.GenerateInviteToken()
	c.Assert(err, qt.IsNil)
	inv, err := fs.GroupInviteRegistry.Create(ctx, models.GroupInvite{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenantID},
		GroupID:             groupID,
		Token:               token,
		CreatedBy:           createdBy,
		ExpiresAt:           expiresAt,
		UsedBy:              usedBy,
		UsedAt:              usedAt,
	})
	c.Assert(err, qt.IsNil)
	return inv.ID
}
