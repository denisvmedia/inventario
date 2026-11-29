package registrytest

import (
	"cmp"
	"context"
	"fmt"
	"sort"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// TimestampEnv is what RunTimestampContract needs from a backend: a context
// that carries User and the group GroupID, and the registries scoped to them.
// User is stored in the users table and the group in location_groups, so a
// row that references either can be written.
type TimestampEnv struct {
	Ctx     context.Context
	Set     *registry.Set
	User    *models.User
	GroupID string
}

// timestampSlack covers a TIMESTAMP column storing a time to the microsecond
// while the Go clock reads nanoseconds.
const timestampSlack = time.Millisecond

// timestampSeq makes the names of one test binary unique, so a backend that
// keeps its rows between subtests refuses none of them.
var timestampSeq atomic.Int64

func nextTimestampName(prefix string) string {
	return fmt.Sprintf("%s-%d-%d", prefix, time.Now().UnixNano(), timestampSeq.Add(1))
}

// rowTimes are the created_at and updated_at of a row; a column the row does
// not have stays zero.
type rowTimes struct {
	createdAt, updatedAt time.Time
}

// written is what a Create or Update returned.
type written struct {
	id    string
	times rowTimes
	// clear zeroes the timestamps of the value the registry returned.
	clear func()
}

// timestampedRow drives one registry of the contract.
type timestampedRow struct {
	table                      string
	hasCreatedAt, hasUpdatedAt bool
	// keepsUpdatedAt marks a row whose update keeps the non-zero timestamps
	// it is given (see models.UpdateStamper).
	keepsUpdatedAt bool
	// create writes a row with the given timestamps, where a zero one is
	// left to the registry.
	create func(c *qt.C, env TimestampEnv, set rowTimes) written
	// read returns the stored timestamps.
	read func(c *qt.C, env TimestampEnv, id string) rowTimes
	// update reads the row, changes a field, lets send set the timestamps
	// the update sends, and writes it.
	update func(c *qt.C, env TimestampEnv, id string, send sendTimes) written
}

// sendTimes sets the timestamps an update sends, starting from the ones it
// read. A column the row does not have gets a pointer nothing reads.
type sendTimes func(createdAt, updatedAt *time.Time)

// clearCreatedAt sends the row as a caller that never read created_at does.
func clearCreatedAt(createdAt, _ *time.Time) { *createdAt = time.Time{} }

// clearTimes sends neither timestamp.
func clearTimes(createdAt, updatedAt *time.Time) {
	*createdAt, *updatedAt = time.Time{}, time.Time{}
}

// sendTime sends at in both timestamps, as a restore that writes the
// archived times over a row does.
func sendTime(at time.Time) sendTimes {
	return func(createdAt, updatedAt *time.Time) { *createdAt, *updatedAt = at, at }
}

// rowCase describes the registry of one table in terms of its model, and
// builds the timestampedRow that drives it.
type rowCase[T any, P interface {
	*T
	models.IDable
}] struct {
	table          string
	keepsUpdatedAt bool
	// times returns the row's created_at and updated_at; nil for a column
	// the row does not have.
	times func(row P) (createdAt, updatedAt *time.Time)
	// newRow returns a valid row to create, writing whatever it references.
	newRow func(c *qt.C, env TimestampEnv) T
	create func(env TimestampEnv, row T) (P, error)
	get    func(env TimestampEnv, id string) (P, error)
	// edit changes a field of a row about to be updated.
	edit   func(row P)
	update func(env TimestampEnv, row T) (P, error)
}

func (rc rowCase[T, P]) timesOf(row P) rowTimes {
	var got rowTimes
	createdAt, updatedAt := rc.times(row)
	if createdAt != nil {
		got.createdAt = *createdAt
	}
	if updatedAt != nil {
		got.updatedAt = *updatedAt
	}
	return got
}

func (rc rowCase[T, P]) written(row P) written {
	return written{
		id:    row.GetID(),
		times: rc.timesOf(row),
		clear: func() {
			createdAt, updatedAt := rc.times(row)
			for _, t := range []*time.Time{createdAt, updatedAt} {
				if t != nil {
					*t = time.Time{}
				}
			}
		},
	}
}

func (rc rowCase[T, P]) build() timestampedRow {
	var probe T
	hasCreatedAt, hasUpdatedAt := rc.times(&probe)
	return timestampedRow{
		table:          rc.table,
		hasCreatedAt:   hasCreatedAt != nil,
		hasUpdatedAt:   hasUpdatedAt != nil,
		keepsUpdatedAt: rc.keepsUpdatedAt,
		create: func(c *qt.C, env TimestampEnv, set rowTimes) written {
			row := rc.newRow(c, env)
			createdAt, updatedAt := rc.times(&row)
			if createdAt != nil {
				*createdAt = set.createdAt
			}
			if updatedAt != nil {
				*updatedAt = set.updatedAt
			}
			created, err := rc.create(env, row)
			c.Assert(err, qt.IsNil)
			return rc.written(created)
		},
		read: func(c *qt.C, env TimestampEnv, id string) rowTimes {
			row, err := rc.get(env, id)
			c.Assert(err, qt.IsNil)
			return rc.timesOf(row)
		},
		update: func(c *qt.C, env TimestampEnv, id string, send sendTimes) written {
			row, err := rc.get(env, id)
			c.Assert(err, qt.IsNil)
			rc.edit(row)
			createdAt, updatedAt := rc.times(row)
			send(cmp.Or(createdAt, new(time.Time)), cmp.Or(updatedAt, new(time.Time)))
			updated, err := rc.update(env, *row)
			c.Assert(err, qt.IsNil)
			return rc.written(updated)
		},
	}
}

func newTimestampFile(c *qt.C, env TimestampEnv) *models.FileEntity {
	c.Helper()
	name := nextTimestampName("timestamps")
	file, err := env.Set.FileRegistry.Create(env.Ctx, models.FileEntity{
		Title:    "Timestamps " + name,
		Type:     models.FileTypeDocument,
		Category: models.FileCategoryDocuments,
		File:     &models.File{Path: name, OriginalPath: "files/" + name + ".pdf", Ext: ".pdf", MIMEType: "application/pdf"},
	})
	c.Assert(err, qt.IsNil)
	return file
}

func newTimestampJob(c *qt.C, env TimestampEnv) *models.ThumbnailGenerationJob {
	c.Helper()
	job, err := env.Set.ThumbnailGenerationJobRegistry.Create(env.Ctx, models.ThumbnailGenerationJob{
		FileID:      newTimestampFile(c, env).ID,
		Status:      models.ThumbnailStatusPending,
		MaxAttempts: 3,
	})
	c.Assert(err, qt.IsNil)
	return job
}

// timestampedRows are the registries whose rows get their timestamps from
// models.CreateStamper and models.UpdateStamper alone: neither the registry
// nor its callers set them.
var timestampedRows = []timestampedRow{
	rowCase[models.Tenant, *models.Tenant]{
		table: "tenants",
		times: func(t *models.Tenant) (*time.Time, *time.Time) { return &t.CreatedAt, &t.UpdatedAt },
		newRow: func(_ *qt.C, _ TimestampEnv) models.Tenant {
			slug := nextTimestampName("timestamps")
			return models.Tenant{Name: "Timestamps " + slug, Slug: slug, Status: models.TenantStatusActive}
		},
		create: func(env TimestampEnv, t models.Tenant) (*models.Tenant, error) {
			return env.Set.TenantRegistry.Create(env.Ctx, t)
		},
		get: func(env TimestampEnv, id string) (*models.Tenant, error) {
			return env.Set.TenantRegistry.Get(env.Ctx, id)
		},
		edit: func(t *models.Tenant) { t.Name += " renamed" },
		update: func(env TimestampEnv, t models.Tenant) (*models.Tenant, error) {
			return env.Set.TenantRegistry.Update(env.Ctx, t)
		},
	}.build(),
	rowCase[models.User, *models.User]{
		table: "users",
		times: func(u *models.User) (*time.Time, *time.Time) { return &u.CreatedAt, &u.UpdatedAt },
		newRow: func(_ *qt.C, env TimestampEnv) models.User {
			return models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.User.TenantID},
				Email:               nextTimestampName("timestamps") + "@example.com",
				Name:                "Timestamps",
				IsActive:            true,
			}
		},
		create: func(env TimestampEnv, u models.User) (*models.User, error) {
			return env.Set.UserRegistry.Create(env.Ctx, u)
		},
		get:  func(env TimestampEnv, id string) (*models.User, error) { return env.Set.UserRegistry.Get(env.Ctx, id) },
		edit: func(u *models.User) { u.Name += " renamed" },
		update: func(env TimestampEnv, u models.User) (*models.User, error) {
			return env.Set.UserRegistry.Update(env.Ctx, u)
		},
	}.build(),
	rowCase[models.LocationGroup, *models.LocationGroup]{
		table: "location_groups",
		times: func(g *models.LocationGroup) (*time.Time, *time.Time) { return &g.CreatedAt, &g.UpdatedAt },
		newRow: func(c *qt.C, env TimestampEnv) models.LocationGroup {
			slug, err := models.GenerateGroupSlug()
			c.Assert(err, qt.IsNil)
			return models.LocationGroup{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.User.TenantID},
				Name:                "Timestamps",
				Slug:                slug,
				Status:              models.LocationGroupStatusActive,
				CreatedBy:           env.User.ID,
				GroupCurrency:       "USD",
			}
		},
		create: func(env TimestampEnv, g models.LocationGroup) (*models.LocationGroup, error) {
			return env.Set.LocationGroupRegistry.Create(env.Ctx, g)
		},
		get: func(env TimestampEnv, id string) (*models.LocationGroup, error) {
			return env.Set.LocationGroupRegistry.Get(env.Ctx, id)
		},
		edit: func(g *models.LocationGroup) { g.Name += " renamed" },
		update: func(env TimestampEnv, g models.LocationGroup) (*models.LocationGroup, error) {
			return env.Set.LocationGroupRegistry.Update(env.Ctx, g)
		},
	}.build(),
	rowCase[models.GroupInvite, *models.GroupInvite]{
		table: "group_invites",
		times: func(i *models.GroupInvite) (*time.Time, *time.Time) { return &i.CreatedAt, nil },
		newRow: func(c *qt.C, env TimestampEnv) models.GroupInvite {
			token, err := models.GenerateInviteToken()
			c.Assert(err, qt.IsNil)
			return models.GroupInvite{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.User.TenantID},
				GroupID:             env.GroupID,
				Token:               token,
				CreatedBy:           env.User.ID,
				ExpiresAt:           models.DBTime(time.Now().Add(time.Hour)),
			}
		},
		create: func(env TimestampEnv, i models.GroupInvite) (*models.GroupInvite, error) {
			return env.Set.GroupInviteRegistry.Create(env.Ctx, i)
		},
		get: func(env TimestampEnv, id string) (*models.GroupInvite, error) {
			return env.Set.GroupInviteRegistry.Get(env.Ctx, id)
		},
		edit: func(i *models.GroupInvite) { i.ExpiresAt = i.ExpiresAt.Add(time.Hour) },
		update: func(env TimestampEnv, i models.GroupInvite) (*models.GroupInvite, error) {
			return env.Set.GroupInviteRegistry.Update(env.Ctx, i)
		},
	}.build(),
	rowCase[models.Tag, *models.Tag]{
		table: "tags",
		times: func(t *models.Tag) (*time.Time, *time.Time) { return &t.CreatedAt, &t.UpdatedAt },
		newRow: func(_ *qt.C, _ TimestampEnv) models.Tag {
			slug := nextTimestampName("timestamps")
			return models.Tag{Kind: models.TagKindCommodity, Slug: slug, Label: "Timestamps " + slug}
		},
		create: func(env TimestampEnv, t models.Tag) (*models.Tag, error) {
			return env.Set.TagRegistry.Create(env.Ctx, t)
		},
		get:  func(env TimestampEnv, id string) (*models.Tag, error) { return env.Set.TagRegistry.Get(env.Ctx, id) },
		edit: func(t *models.Tag) { t.Label += " renamed" },
		update: func(env TimestampEnv, t models.Tag) (*models.Tag, error) {
			return env.Set.TagRegistry.Update(env.Ctx, t)
		},
	}.build(),
	rowCase[models.FileEntity, *models.FileEntity]{
		table:          "files",
		keepsUpdatedAt: true,
		times:          func(f *models.FileEntity) (*time.Time, *time.Time) { return &f.CreatedAt, &f.UpdatedAt },
		newRow: func(_ *qt.C, _ TimestampEnv) models.FileEntity {
			name := nextTimestampName("timestamps")
			return models.FileEntity{
				Title:    "Timestamps " + name,
				Type:     models.FileTypeDocument,
				Category: models.FileCategoryDocuments,
				File:     &models.File{Path: name, OriginalPath: "files/" + name + ".pdf", Ext: ".pdf", MIMEType: "application/pdf"},
			}
		},
		create: func(env TimestampEnv, f models.FileEntity) (*models.FileEntity, error) {
			return env.Set.FileRegistry.Create(env.Ctx, f)
		},
		get: func(env TimestampEnv, id string) (*models.FileEntity, error) {
			return env.Set.FileRegistry.Get(env.Ctx, id)
		},
		edit: func(f *models.FileEntity) { f.Title += " renamed" },
		update: func(env TimestampEnv, f models.FileEntity) (*models.FileEntity, error) {
			return env.Set.FileRegistry.Update(env.Ctx, f)
		},
	}.build(),
	rowCase[models.GroupNotificationPref, *models.GroupNotificationPref]{
		table: "group_notification_prefs",
		times: func(p *models.GroupNotificationPref) (*time.Time, *time.Time) { return &p.CreatedAt, &p.UpdatedAt },
		newRow: func(_ *qt.C, env TimestampEnv) models.GroupNotificationPref {
			return models.GroupNotificationPref{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.User.TenantID},
				GroupID:             env.GroupID,
				UserID:              env.User.ID,
				Category:            nextTimestampName("timestamps"),
				Enabled:             true,
			}
		},
		create: func(env TimestampEnv, p models.GroupNotificationPref) (*models.GroupNotificationPref, error) {
			return env.Set.GroupNotificationPrefRegistry.Create(env.Ctx, p)
		},
		get: func(env TimestampEnv, id string) (*models.GroupNotificationPref, error) {
			return env.Set.GroupNotificationPrefRegistry.Get(env.Ctx, id)
		},
		edit: func(p *models.GroupNotificationPref) { p.Enabled = !p.Enabled },
		update: func(env TimestampEnv, p models.GroupNotificationPref) (*models.GroupNotificationPref, error) {
			return env.Set.GroupNotificationPrefRegistry.Update(env.Ctx, p)
		},
	}.build(),
	rowCase[models.ThumbnailGenerationJob, *models.ThumbnailGenerationJob]{
		table: "thumbnail_generation_jobs",
		times: func(j *models.ThumbnailGenerationJob) (*time.Time, *time.Time) { return &j.CreatedAt, &j.UpdatedAt },
		newRow: func(c *qt.C, env TimestampEnv) models.ThumbnailGenerationJob {
			return models.ThumbnailGenerationJob{
				FileID:      newTimestampFile(c, env).ID,
				Status:      models.ThumbnailStatusPending,
				MaxAttempts: 3,
			}
		},
		create: func(env TimestampEnv, j models.ThumbnailGenerationJob) (*models.ThumbnailGenerationJob, error) {
			return env.Set.ThumbnailGenerationJobRegistry.Create(env.Ctx, j)
		},
		get: func(env TimestampEnv, id string) (*models.ThumbnailGenerationJob, error) {
			return env.Set.ThumbnailGenerationJobRegistry.Get(env.Ctx, id)
		},
		edit: func(j *models.ThumbnailGenerationJob) { j.AttemptCount++ },
		update: func(env TimestampEnv, j models.ThumbnailGenerationJob) (*models.ThumbnailGenerationJob, error) {
			return env.Set.ThumbnailGenerationJobRegistry.Update(env.Ctx, j)
		},
	}.build(),
	rowCase[models.UserConcurrencySlot, *models.UserConcurrencySlot]{
		table: "user_concurrency_slots",
		times: func(s *models.UserConcurrencySlot) (*time.Time, *time.Time) { return &s.CreatedAt, &s.UpdatedAt },
		newRow: func(c *qt.C, env TimestampEnv) models.UserConcurrencySlot {
			return models.UserConcurrencySlot{JobID: newTimestampJob(c, env).ID, Status: models.SlotStatusActive}
		},
		create: func(env TimestampEnv, s models.UserConcurrencySlot) (*models.UserConcurrencySlot, error) {
			return env.Set.UserConcurrencySlotRegistry.Create(env.Ctx, s)
		},
		get: func(env TimestampEnv, id string) (*models.UserConcurrencySlot, error) {
			return env.Set.UserConcurrencySlotRegistry.Get(env.Ctx, id)
		},
		edit: func(s *models.UserConcurrencySlot) { s.Status = models.SlotStatusProcessing },
		update: func(env TimestampEnv, s models.UserConcurrencySlot) (*models.UserConcurrencySlot, error) {
			return env.Set.UserConcurrencySlotRegistry.Update(env.Ctx, s)
		},
	}.build(),
	// operation_slots.created_at has no column default but is NOT NULL, so
	// it is stamped the same way.
	rowCase[models.OperationSlot, *models.OperationSlot]{
		table: "operation_slots",
		times: func(s *models.OperationSlot) (*time.Time, *time.Time) { return &s.CreatedAt, nil },
		newRow: func(_ *qt.C, _ TimestampEnv) models.OperationSlot {
			return models.OperationSlot{
				SlotID:        int(timestampSeq.Add(1)),
				OperationName: "timestamps",
				ExpiresAt:     models.DBTime(time.Now().Add(time.Hour)),
			}
		},
		create: func(env TimestampEnv, s models.OperationSlot) (*models.OperationSlot, error) {
			return env.Set.OperationSlotRegistry.Create(env.Ctx, s)
		},
		get: func(env TimestampEnv, id string) (*models.OperationSlot, error) {
			return env.Set.OperationSlotRegistry.Get(env.Ctx, id)
		},
		edit: func(s *models.OperationSlot) { s.ExpiresAt = s.ExpiresAt.Add(time.Hour) },
		update: func(env TimestampEnv, s models.OperationSlot) (*models.OperationSlot, error) {
			return env.Set.OperationSlotRegistry.Update(env.Ctx, s)
		},
	}.build(),
}

// TimestampContractTables returns the tables RunTimestampContract covers.
func TimestampContractTables() []string {
	tables := make([]string, 0, len(timestampedRows))
	for _, row := range timestampedRows {
		tables = append(tables, row.table)
	}
	sort.Strings(tables)
	return tables
}

// RunTimestampContract checks that the registries in timestampedRows keep
// created_at and updated_at: Create records the time of the write unless the
// caller set one, stores a time in UTC to the microsecond and returns what it
// stored, and Update keeps the stored created_at and moves updated_at to the
// time of the write. A row marked keepsUpdatedAt keeps the timestamps an
// update sends and fills only a zero one: created_at from the stored row,
// updated_at with the time of the write. What Create and Update return is the
// caller's copy: a change to it leaves the stored row as it was.
func RunTimestampContract(t *testing.T, newEnv func(t *testing.T) TimestampEnv) {
	t.Helper()

	tests := []struct {
		name string
		run  func(t *testing.T, row timestampedRow, newEnv func(t *testing.T) TimestampEnv)
	}{
		{"create records the time of the write", timestampContractCreate},
		{"create keeps the timestamps the caller set", timestampContractCallerSet},
		{"update keeps created_at and moves updated_at", timestampContractUpdate},
		{"create and update return a copy of the row", timestampContractCopy},
	}
	for _, row := range timestampedRows {
		for _, tt := range tests {
			t.Run(row.table+" "+tt.name, func(t *testing.T) {
				tt.run(t, row, newEnv)
			})
		}
	}
}

func timestampContractCreate(t *testing.T, row timestampedRow, newEnv func(t *testing.T) TimestampEnv) {
	c := qt.New(t)
	env := newEnv(t)

	before := time.Now()
	created := row.create(c, env, rowTimes{})
	after := time.Now()

	stored := row.read(c, env, created.id)
	if row.hasCreatedAt {
		checkWithin(c, "created_at", stored.createdAt, before, after)
	}
	if row.hasUpdatedAt {
		checkWithin(c, "updated_at", stored.updatedAt, before, after)
	}
	if row.hasCreatedAt && row.hasUpdatedAt {
		checkSameTime(c, "updated_at", stored.updatedAt, stored.createdAt)
	}
	checkReturned(c, created, stored)
}

func timestampContractCallerSet(t *testing.T, row timestampedRow, newEnv func(t *testing.T) TimestampEnv) {
	sets := []struct {
		name string
		at   time.Time
	}{
		{name: "in UTC", at: time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)},
		{name: "in another zone, to the nanosecond", at: time.Date(2020, time.March, 4, 7, 6, 7, 123456789, time.FixedZone("UTC+2", 2*60*60))},
	}
	for _, set := range sets {
		t.Run(set.name, func(t *testing.T) {
			c := qt.New(t)
			env := newEnv(t)
			want := set.at.Truncate(time.Microsecond)

			created := row.create(c, env, rowTimes{set.at, set.at})

			stored := row.read(c, env, created.id)
			if row.hasCreatedAt {
				checkSameTime(c, "created_at", stored.createdAt, want)
				checkUTC(c, "created_at", stored.createdAt)
				checkUTC(c, "returned created_at", created.times.createdAt)
			}
			if row.hasUpdatedAt {
				checkSameTime(c, "updated_at", stored.updatedAt, want)
				checkUTC(c, "updated_at", stored.updatedAt)
				checkUTC(c, "returned updated_at", created.times.updatedAt)
			}
			checkReturned(c, created, stored)
		})
	}
}

func timestampContractUpdate(t *testing.T, row timestampedRow, newEnv func(t *testing.T) TimestampEnv) {
	c := qt.New(t)
	env := newEnv(t)
	set := time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)
	created := row.create(c, env, rowTimes{set, set})

	before := time.Now()
	updated := row.update(c, env, created.id, clearCreatedAt)
	after := time.Now()

	stored := row.read(c, env, created.id)
	if row.hasCreatedAt {
		checkSameTime(c, "created_at", stored.createdAt, set)
	}
	switch {
	case !row.hasUpdatedAt:
	case row.keepsUpdatedAt:
		checkSameTime(c, "updated_at the update kept", stored.updatedAt, set)
	default:
		checkWithin(c, "updated_at", stored.updatedAt, before, after)
	}
	checkReturned(c, updated, stored)

	if !row.hasUpdatedAt || !row.keepsUpdatedAt {
		return
	}
	before = time.Now()
	updated = row.update(c, env, created.id, clearTimes)
	after = time.Now()

	stored = row.read(c, env, created.id)
	checkSameTime(c, "created_at after an update without updated_at", stored.createdAt, set)
	checkWithin(c, "updated_at after an update without it", stored.updatedAt, before, after)
	checkReturned(c, updated, stored)

	restored := time.Date(2019, time.July, 8, 9, 10, 11, 0, time.UTC)
	updated = row.update(c, env, created.id, sendTime(restored))

	stored = row.read(c, env, created.id)
	checkSameTime(c, "created_at an update sent", stored.createdAt, restored)
	checkSameTime(c, "updated_at an update sent", stored.updatedAt, restored)
	checkReturned(c, updated, stored)
}

func timestampContractCopy(t *testing.T, row timestampedRow, newEnv func(t *testing.T) TimestampEnv) {
	c := qt.New(t)
	env := newEnv(t)

	created := row.create(c, env, rowTimes{})
	created.clear()
	stored := row.read(c, env, created.id)
	checkSameTime(c, "created_at after clearing what Create returned", stored.createdAt, created.times.createdAt)
	checkSameTime(c, "updated_at after clearing what Create returned", stored.updatedAt, created.times.updatedAt)

	updated := row.update(c, env, created.id, clearTimes)
	updated.clear()
	stored = row.read(c, env, created.id)
	checkSameTime(c, "created_at after clearing what Update returned", stored.createdAt, updated.times.createdAt)
	checkSameTime(c, "updated_at after clearing what Update returned", stored.updatedAt, updated.times.updatedAt)
}

// checkReturned checks that a Create or Update returned the timestamps it
// stored.
func checkReturned(c *qt.C, got written, stored rowTimes) {
	c.Helper()
	checkSameTime(c, "returned created_at", got.times.createdAt, stored.createdAt)
	checkSameTime(c, "returned updated_at", got.times.updatedAt, stored.updatedAt)
}

// checkSameTime checks that got is the instant want is.
func checkSameTime(c *qt.C, field string, got, want time.Time) {
	c.Helper()
	c.Check(got.Equal(want), qt.IsTrue, qt.Commentf("%s %s, want %s", field, got, want))
}

// checkUTC checks that got is in UTC. A timestamp column has no time zone,
// so a registry converts a time to UTC before it stores it, and the stored
// value reads back in UTC.
func checkUTC(c *qt.C, field string, got time.Time) {
	c.Helper()
	c.Check(got.Location(), qt.Equals, time.UTC, qt.Commentf("%s %s", field, got))
}

// checkWithin checks that got lies between before and after, give or take
// timestampSlack.
func checkWithin(c *qt.C, field string, got, before, after time.Time) {
	c.Helper()
	c.Check(got.Before(before.Add(-timestampSlack)), qt.IsFalse, qt.Commentf("%s %s, write started %s", field, got, before))
	c.Check(got.After(after.Add(timestampSlack)), qt.IsFalse, qt.Commentf("%s %s, write ended %s", field, got, after))
}
