package models

import "time"

// DBTime is t as a TIMESTAMP column stores it: in UTC, to the microsecond.
// pgx writes the wall clock of a time into such a column whatever its zone,
// and the column drops what is below a microsecond. The server pins
// time.Local to UTC (internal/utcclock), but a time can still carry another
// zone, such as one a caller parsed with an offset. A row stamped with DBTime
// holds what a read of it returns, on either backend.
func DBTime(t time.Time) time.Time {
	return t.UTC().Truncate(time.Microsecond)
}

// CreateStamper is a row whose created_at or updated_at column defaults to
// CURRENT_TIMESTAMP. The postgres store's insert names every db-tagged column,
// so the default never fires; the store calls StampCreated on every row it
// inserts instead, and the memory base registry does the same on Create.
// The store stamps in its insert, after a group repository's prepare hook ran,
// while on update it stamps before the hook.
type CreateStamper interface {
	// StampCreated sets each zero timestamp of a new row to now and converts
	// each timestamp with DBTime. A time the caller set, such as one a restore
	// copies from an archive or a seed backdates, is kept.
	StampCreated(now time.Time)
}

// UpdateStamper is a row whose timestamps an update maintains. The postgres
// store calls StampUpdated with the stored row before it writes the new one,
// and the memory base registry does the same on Update. Most rows keep the
// stored created_at and set updated_at to now; a row whose updates must not
// move updated_at says so on its method.
type UpdateStamper[T any] interface {
	StampUpdated(now time.Time, stored *T)
}

// stampCreated is StampCreated for the given timestamps of a row.
func stampCreated(now time.Time, times ...*time.Time) {
	for _, t := range times {
		if t.IsZero() {
			*t = now
		}
		*t = DBTime(*t)
	}
}

// stampTouched is StampUpdated for a row with both timestamps: the stored
// created_at is kept and updated_at becomes now.
func stampTouched(now, storedCreatedAt time.Time, createdAt, updatedAt *time.Time) {
	*createdAt = storedCreatedAt
	*updatedAt = DBTime(now)
}

// FileEntity keeps the timestamps an update sets. Backfills and the category
// placement update a file without changing it for its owner, and a restore
// writes the archived times over an existing file. A zero created_at becomes
// the stored one and a zero updated_at becomes now.

func (fe *FileEntity) StampCreated(now time.Time) { stampCreated(now, &fe.CreatedAt, &fe.UpdatedAt) }

func (fe *FileEntity) StampUpdated(now time.Time, stored *FileEntity) {
	if fe.CreatedAt.IsZero() {
		fe.CreatedAt = stored.CreatedAt
	}
	stampCreated(now, &fe.UpdatedAt)
	fe.CreatedAt = DBTime(fe.CreatedAt)
}

// Rows with created_at and updated_at: an update keeps the stored created_at
// and sets updated_at to now.

func (u *BackofficeUser) StampCreated(now time.Time) { stampCreated(now, &u.CreatedAt, &u.UpdatedAt) }

func (u *BackofficeUser) StampUpdated(now time.Time, stored *BackofficeUser) {
	stampTouched(now, stored.CreatedAt, &u.CreatedAt, &u.UpdatedAt)
}

func (m *BackofficeUserMFASecret) StampCreated(now time.Time) {
	stampCreated(now, &m.CreatedAt, &m.UpdatedAt)
}

func (m *BackofficeUserMFASecret) StampUpdated(now time.Time, stored *BackofficeUserMFASecret) {
	stampTouched(now, stored.CreatedAt, &m.CreatedAt, &m.UpdatedAt)
}

func (d *CommodityDraft) StampCreated(now time.Time) { stampCreated(now, &d.CreatedAt, &d.UpdatedAt) }

func (d *CommodityDraft) StampUpdated(now time.Time, stored *CommodityDraft) {
	stampTouched(now, stored.CreatedAt, &d.CreatedAt, &d.UpdatedAt)
}

func (l *CommodityLoan) StampCreated(now time.Time) { stampCreated(now, &l.CreatedAt, &l.UpdatedAt) }

func (l *CommodityLoan) StampUpdated(now time.Time, stored *CommodityLoan) {
	stampTouched(now, stored.CreatedAt, &l.CreatedAt, &l.UpdatedAt)
}

func (r *CommodityReminder) StampCreated(now time.Time) {
	stampCreated(now, &r.CreatedAt, &r.UpdatedAt)
}

func (r *CommodityReminder) StampUpdated(now time.Time, stored *CommodityReminder) {
	stampTouched(now, stored.CreatedAt, &r.CreatedAt, &r.UpdatedAt)
}

func (s *CommodityService) StampCreated(now time.Time) { stampCreated(now, &s.CreatedAt, &s.UpdatedAt) }

func (s *CommodityService) StampUpdated(now time.Time, stored *CommodityService) {
	stampTouched(now, stored.CreatedAt, &s.CreatedAt, &s.UpdatedAt)
}

func (d *CustomFieldDefinition) StampCreated(now time.Time) {
	stampCreated(now, &d.CreatedAt, &d.UpdatedAt)
}

func (d *CustomFieldDefinition) StampUpdated(now time.Time, stored *CustomFieldDefinition) {
	stampTouched(now, stored.CreatedAt, &d.CreatedAt, &d.UpdatedAt)
}

func (p *GroupNotificationPref) StampCreated(now time.Time) {
	stampCreated(now, &p.CreatedAt, &p.UpdatedAt)
}

func (p *GroupNotificationPref) StampUpdated(now time.Time, stored *GroupNotificationPref) {
	stampTouched(now, stored.CreatedAt, &p.CreatedAt, &p.UpdatedAt)
}

func (c *IntakeCandidate) StampCreated(now time.Time) { stampCreated(now, &c.CreatedAt, &c.UpdatedAt) }

func (c *IntakeCandidate) StampUpdated(now time.Time, stored *IntakeCandidate) {
	stampTouched(now, stored.CreatedAt, &c.CreatedAt, &c.UpdatedAt)
}

func (d *IntakeDocument) StampCreated(now time.Time) { stampCreated(now, &d.CreatedAt, &d.UpdatedAt) }

func (d *IntakeDocument) StampUpdated(now time.Time, stored *IntakeDocument) {
	stampTouched(now, stored.CreatedAt, &d.CreatedAt, &d.UpdatedAt)
}

func (d *DocumentReference) StampCreated(now time.Time) {
	stampCreated(now, &d.CreatedAt, &d.UpdatedAt)
}

func (d *DocumentReference) StampUpdated(now time.Time, stored *DocumentReference) {
	stampTouched(now, stored.CreatedAt, &d.CreatedAt, &d.UpdatedAt)
}

func (l *DocumentReferenceLink) StampCreated(now time.Time) { stampCreated(now, &l.CreatedAt) }

func (l *DocumentReferenceLink) StampUpdated(_ time.Time, stored *DocumentReferenceLink) {
	l.CreatedAt = stored.CreatedAt
}

func (s *IntakeSession) StampCreated(now time.Time) { stampCreated(now, &s.CreatedAt, &s.UpdatedAt) }

func (s *IntakeSession) StampUpdated(now time.Time, stored *IntakeSession) {
	stampTouched(now, stored.CreatedAt, &s.CreatedAt, &s.UpdatedAt)
}

func (s *IntakeSource) StampCreated(now time.Time) { stampCreated(now, &s.CreatedAt, &s.UpdatedAt) }

func (s *IntakeSource) StampUpdated(now time.Time, stored *IntakeSource) {
	stampTouched(now, stored.CreatedAt, &s.CreatedAt, &s.UpdatedAt)
}

func (t *ItemType) StampCreated(now time.Time) { stampCreated(now, &t.CreatedAt, &t.UpdatedAt) }

func (t *ItemType) StampUpdated(now time.Time, stored *ItemType) {
	stampTouched(now, stored.CreatedAt, &t.CreatedAt, &t.UpdatedAt)
}

func (lg *LocationGroup) StampCreated(now time.Time) { stampCreated(now, &lg.CreatedAt, &lg.UpdatedAt) }

func (lg *LocationGroup) StampUpdated(now time.Time, stored *LocationGroup) {
	stampTouched(now, stored.CreatedAt, &lg.CreatedAt, &lg.UpdatedAt)
}

func (m *MaintenanceSchedule) StampCreated(now time.Time) {
	stampCreated(now, &m.CreatedAt, &m.UpdatedAt)
}

func (m *MaintenanceSchedule) StampUpdated(now time.Time, stored *MaintenanceSchedule) {
	stampTouched(now, stored.CreatedAt, &m.CreatedAt, &m.UpdatedAt)
}

func (v *SavedView) StampCreated(now time.Time) { stampCreated(now, &v.CreatedAt, &v.UpdatedAt) }

func (v *SavedView) StampUpdated(now time.Time, stored *SavedView) {
	stampTouched(now, stored.CreatedAt, &v.CreatedAt, &v.UpdatedAt)
}

func (p *SavedViewPlacement) StampCreated(now time.Time) {
	stampCreated(now, &p.CreatedAt, &p.UpdatedAt)
}

func (p *SavedViewPlacement) StampUpdated(now time.Time, stored *SavedViewPlacement) {
	stampTouched(now, stored.CreatedAt, &p.CreatedAt, &p.UpdatedAt)
}

func (s *Seller) StampCreated(now time.Time) { stampCreated(now, &s.CreatedAt, &s.UpdatedAt) }

func (s *Seller) StampUpdated(now time.Time, stored *Seller) {
	stampTouched(now, stored.CreatedAt, &s.CreatedAt, &s.UpdatedAt)
}

func (s *SupplyLink) StampCreated(now time.Time) { stampCreated(now, &s.CreatedAt, &s.UpdatedAt) }

func (s *SupplyLink) StampUpdated(now time.Time, stored *SupplyLink) {
	stampTouched(now, stored.CreatedAt, &s.CreatedAt, &s.UpdatedAt)
}

func (t *Tag) StampCreated(now time.Time) { stampCreated(now, &t.CreatedAt, &t.UpdatedAt) }

func (t *Tag) StampUpdated(now time.Time, stored *Tag) {
	stampTouched(now, stored.CreatedAt, &t.CreatedAt, &t.UpdatedAt)
}

func (t *Tenant) StampCreated(now time.Time) { stampCreated(now, &t.CreatedAt, &t.UpdatedAt) }

func (t *Tenant) StampUpdated(now time.Time, stored *Tenant) {
	stampTouched(now, stored.CreatedAt, &t.CreatedAt, &t.UpdatedAt)
}

func (t *ThumbnailGenerationJob) StampCreated(now time.Time) {
	stampCreated(now, &t.CreatedAt, &t.UpdatedAt)
}

func (t *ThumbnailGenerationJob) StampUpdated(now time.Time, stored *ThumbnailGenerationJob) {
	stampTouched(now, stored.CreatedAt, &t.CreatedAt, &t.UpdatedAt)
}

func (u *User) StampCreated(now time.Time) { stampCreated(now, &u.CreatedAt, &u.UpdatedAt) }

func (u *User) StampUpdated(now time.Time, stored *User) {
	stampTouched(now, stored.CreatedAt, &u.CreatedAt, &u.UpdatedAt)
}

func (u *UserConcurrencySlot) StampCreated(now time.Time) {
	stampCreated(now, &u.CreatedAt, &u.UpdatedAt)
}

func (u *UserConcurrencySlot) StampUpdated(now time.Time, stored *UserConcurrencySlot) {
	stampTouched(now, stored.CreatedAt, &u.CreatedAt, &u.UpdatedAt)
}

func (u *UserMFASecret) StampCreated(now time.Time) { stampCreated(now, &u.CreatedAt, &u.UpdatedAt) }

func (u *UserMFASecret) StampUpdated(now time.Time, stored *UserMFASecret) {
	stampTouched(now, stored.CreatedAt, &u.CreatedAt, &u.UpdatedAt)
}

// Rows with created_at only: an update keeps the stored created_at.

func (t *APIToken) StampCreated(now time.Time) { stampCreated(now, &t.CreatedAt) }

func (t *APIToken) StampUpdated(_ time.Time, stored *APIToken) { t.CreatedAt = stored.CreatedAt }

func (rt *BackofficeRefreshToken) StampCreated(now time.Time) { stampCreated(now, &rt.CreatedAt) }

func (rt *BackofficeRefreshToken) StampUpdated(_ time.Time, stored *BackofficeRefreshToken) {
	rt.CreatedAt = stored.CreatedAt
}

func (a *CommodityScanAudit) StampCreated(now time.Time) { stampCreated(now, &a.CreatedAt) }

func (a *CommodityScanAudit) StampUpdated(_ time.Time, stored *CommodityScanAudit) {
	a.CreatedAt = stored.CreatedAt
}

func (m *CurrencyMigration) StampCreated(now time.Time) { stampCreated(now, &m.CreatedAt) }

func (m *CurrencyMigration) StampUpdated(_ time.Time, stored *CurrencyMigration) {
	m.CreatedAt = stored.CreatedAt
}

func (r *CurrencyMigrationAuditRow) StampCreated(now time.Time) { stampCreated(now, &r.CreatedAt) }

func (r *CurrencyMigrationAuditRow) StampUpdated(_ time.Time, stored *CurrencyMigrationAuditRow) {
	r.CreatedAt = stored.CreatedAt
}

func (ev *EmailVerification) StampCreated(now time.Time) { stampCreated(now, &ev.CreatedAt) }

func (ev *EmailVerification) StampUpdated(_ time.Time, stored *EmailVerification) {
	ev.CreatedAt = stored.CreatedAt
}

func (l *FileLink) StampCreated(now time.Time) { stampCreated(now, &l.CreatedAt) }

func (l *FileLink) StampUpdated(_ time.Time, stored *FileLink) { l.CreatedAt = stored.CreatedAt }

func (gi *GroupInvite) StampCreated(now time.Time) { stampCreated(now, &gi.CreatedAt) }

func (gi *GroupInvite) StampUpdated(_ time.Time, stored *GroupInvite) {
	gi.CreatedAt = stored.CreatedAt
}

func (e *ItemTypeCustomField) StampCreated(now time.Time) { stampCreated(now, &e.CreatedAt) }

func (e *ItemTypeCustomField) StampUpdated(_ time.Time, stored *ItemTypeCustomField) {
	e.CreatedAt = stored.CreatedAt
}

func (e *LoginEvent) StampCreated(now time.Time) { stampCreated(now, &e.CreatedAt) }

func (e *LoginEvent) StampUpdated(_ time.Time, stored *LoginEvent) { e.CreatedAt = stored.CreatedAt }

func (mlt *MagicLinkToken) StampCreated(now time.Time) { stampCreated(now, &mlt.CreatedAt) }

func (mlt *MagicLinkToken) StampUpdated(_ time.Time, stored *MagicLinkToken) {
	mlt.CreatedAt = stored.CreatedAt
}

func (o *OperationSlot) StampCreated(now time.Time) { stampCreated(now, &o.CreatedAt) }

func (o *OperationSlot) StampUpdated(_ time.Time, stored *OperationSlot) {
	o.CreatedAt = stored.CreatedAt
}

func (pr *PasswordReset) StampCreated(now time.Time) { stampCreated(now, &pr.CreatedAt) }

func (pr *PasswordReset) StampUpdated(_ time.Time, stored *PasswordReset) {
	pr.CreatedAt = stored.CreatedAt
}

func (e *PersonalDataExport) StampCreated(now time.Time) { stampCreated(now, &e.CreatedAt) }

func (e *PersonalDataExport) StampUpdated(_ time.Time, stored *PersonalDataExport) {
	e.CreatedAt = stored.CreatedAt
}

func (rt *RefreshToken) StampCreated(now time.Time) { stampCreated(now, &rt.CreatedAt) }

func (rt *RefreshToken) StampUpdated(_ time.Time, stored *RefreshToken) {
	rt.CreatedAt = stored.CreatedAt
}

// Rows with updated_at only: an update sets it to now.

func (v *CustomFieldValue) StampCreated(now time.Time) { stampCreated(now, &v.UpdatedAt) }

func (v *CustomFieldValue) StampUpdated(now time.Time, _ *CustomFieldValue) {
	v.UpdatedAt = DBTime(now)
}

func (w *WorkerControl) StampCreated(now time.Time) { stampCreated(now, &w.UpdatedAt) }

func (w *WorkerControl) StampUpdated(now time.Time, _ *WorkerControl) { w.UpdatedAt = DBTime(now) }
