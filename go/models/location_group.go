package models

import (
	"context"
	"crypto/rand"
	"database/sql/driver"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"time"

	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/models/rules"
)

var (
	_ validation.Validatable            = (*LocationGroupStatus)(nil)
	_ validation.Validatable            = (*LocationGroup)(nil)
	_ validation.ValidatableWithContext = (*LocationGroup)(nil)
	_ TenantAwareIDable                 = (*LocationGroup)(nil)
)

// LocationGroupStatus represents the status of a location group.
type LocationGroupStatus string

const (
	LocationGroupStatusActive          LocationGroupStatus = "active"
	LocationGroupStatusPendingDeletion LocationGroupStatus = "pending_deletion"
)

// Validate implements the validation.Validatable interface for LocationGroupStatus.
func (s LocationGroupStatus) Validate() error {
	switch s {
	case LocationGroupStatusActive, LocationGroupStatusPendingDeletion:
		return nil
	default:
		return validation.NewError("validation_invalid_location_group_status", "must be one of: active, pending_deletion")
	}
}

// Enable RLS for multi-tenant isolation (tenant-only; group access is controlled at application level)
//
//ptah:schema:rls:enable table="location_groups" comment="Enable RLS for multi-tenant location group isolation"
//ptah:schema:rls:policy name="location_group_tenant_isolation" table="location_groups" for="ALL" to="inventario_app" using="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != ''" with_check="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != ''" comment="Ensures location groups are isolated by tenant; group-level access is enforced in application logic via memberships"
//ptah:schema:rls:policy name="location_group_background_worker_access" table="location_groups" for="ALL" to="inventario_background_worker" using="true" with_check="true" comment="Allows background workers to access all location groups for processing"

//ptah:schema:table name="location_groups"
type LocationGroup struct {
	//ptah:embedded mode="inline"
	TenantAwareEntityID

	// Slug is a non-human-readable, randomly generated identifier used in URLs.
	// It must be infeasible to guess or brute-force (22+ chars, base64url).
	// Immutable after creation (this decision may be revisited — see issue #1219 §2).
	//ptah:schema:field name="slug" type="TEXT" not_null="true"
	Slug string `json:"slug" db:"slug" userinput:"false"`

	// Name is a human-readable display name visible only to group members.
	//ptah:schema:field name="name" type="TEXT" not_null="true"
	Name string `json:"name" db:"name"`

	// Icon is an optional emoji from the curated set in
	// models.ValidGroupIcons. Empty string means "no icon". Issue #1255.
	//ptah:schema:field name="icon" type="TEXT"
	Icon string `json:"icon" db:"icon"`

	// Description is a free-form one-liner rendered as the muted subtitle
	// on the group settings page and the sidebar group-switcher. Empty
	// string means "no description" — same convention as Location.Description
	// (#1531 item 4). Issue #1647.
	//ptah:schema:field name="description" type="TEXT" not_null="true" default=""
	Description string `json:"description" db:"description"`

	// Status indicates whether the group is active or pending deletion.
	//ptah:schema:field name="status" type="TEXT" not_null="true" default="active"
	Status LocationGroupStatus `json:"status" db:"status"`

	// CreatedBy is the user ID of the group creator.
	//ptah:schema:field name="created_by" type="TEXT" not_null="true" foreign="users(id)" foreign_key_name="fk_location_group_created_by"
	CreatedBy string `json:"created_by" db:"created_by" userinput:"false"`

	// GroupCurrency is the ISO-4217 code the group values its inventory in. It is
	// a property of the group (not the user) because a user can belong to
	// groups valued in different currencies. Admins change it via the group's
	// update endpoint; changing it triggers a reprice of the group's commodities.
	//ptah:schema:field name="group_currency" type="TEXT" not_null="true" default="USD"
	GroupCurrency Currency `json:"group_currency" db:"group_currency"`

	// HiddenSections lists the sections the group hides for all its members
	// (see GroupSection). Empty for a group that hides nothing. Admins change
	// it through the group's update endpoints; every member reads it with the
	// group.
	//ptah:schema:field name="hidden_sections" type="JSONB" not_null="true" default_expr="'[]'"
	HiddenSections GroupSections `json:"hidden_sections" db:"hidden_sections"`

	// Settings holds group settings written by their own endpoints, such as
	// the group's AI scan providers under "ai_vision" (#3169), whose API keys
	// are stored encrypted. Never part of the group's JSON.
	//ptah:schema:field name="settings" type="JSONB" not_null="true" default_expr="'{}'"
	Settings GroupSettings `json:"-" db:"settings" userinput:"false"`

	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time `json:"created_at" db:"created_at" userinput:"false"`
	//ptah:schema:field name="updated_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	UpdatedAt time.Time `json:"updated_at" db:"updated_at" userinput:"false"`

	// CurrencyMigrationID is the in-flight currency_migrations row that
	// currently holds this group's commodity write lock (issue #202).
	// NULL when the group is not migrating. Read-only on the JSON:API —
	// the wizard PATCH for /groups never accepts it; the migration
	// worker writes it through the registry layer.
	//
	// Cycles with currency_migrations.group_id (group_id → location_groups.id);
	// ptah's topological sort handles the pair via deferred FK creation.
	//ptah:schema:field name="currency_migration_id" type="TEXT" foreign="currency_migrations(id)" foreign_key_name="fk_location_group_currency_migration" on_delete="SET NULL"
	CurrencyMigrationID *string `json:"currency_migration_id,omitempty" db:"currency_migration_id" userinput:"false" readonly:"true"`

	// MembersCount is the count of accepted memberships
	// (pending invites excluded) populated by the /groups
	// handlers. Not stored — see issue #1650.
	MembersCount int `json:"members_count" db:"-" userinput:"false" readonly:"true"`

	// CurrentUserRole is the caller's GroupRole within this group, populated
	// by the /groups handlers from the request's authenticated user. It lets
	// surfaces like the Profile page Groups tab (#1653) render a per-tile
	// role badge in one round-trip instead of fetching memberships per
	// group. nil when the lister has no associated user (system-mode
	// callers — none exist today on /groups, but the field is optional so
	// non-authenticated paths don't synthesize a misleading role).
	CurrentUserRole *GroupRole `json:"current_user_role,omitempty" db:"-" userinput:"false" readonly:"true"`
}

// GroupSettings holds a group's settings, keyed by setting, stored as one
// JSONB object. A nil map is stored as an empty object.
type GroupSettings map[string]any

// Value implements driver.Valuer.
func (gs GroupSettings) Value() (driver.Value, error) {
	if gs == nil {
		return []byte("{}"), nil
	}
	return json.Marshal(gs)
}

// Scan implements sql.Scanner.
func (gs *GroupSettings) Scan(value any) error {
	switch v := value.(type) {
	case nil:
		*gs = nil
		return nil
	case []byte:
		return json.Unmarshal(v, gs)
	case string:
		return json.Unmarshal([]byte(v), gs)
	default:
		return fmt.Errorf("cannot scan group settings from %T", value)
	}
}

// LocationGroupIndexes defines PostgreSQL indexes for the location_groups table.
type LocationGroupIndexes struct {
	// Unique index for the immutable UUID (deduplication key for import/restore)
	//ptah:schema:index name="idx_location_groups_uuid" fields="uuid" unique="true" table="location_groups"
	_ int

	// Unique index for slug within tenant
	//ptah:schema:index name="idx_location_groups_tenant_slug" fields="tenant_id,slug" unique="true" table="location_groups"
	_ int

	// Index for tenant-based queries
	//ptah:schema:index name="idx_location_groups_tenant_id" fields="tenant_id" table="location_groups"
	_ int

	// Index for status filtering
	//ptah:schema:index name="idx_location_groups_status" fields="status" table="location_groups"
	_ int
}

func (*LocationGroup) Validate() error {
	return ErrMustUseValidateWithContext
}

func (lg *LocationGroup) ValidateWithContext(ctx context.Context) error {
	fields := make([]*validation.FieldRules, 0)

	fields = append(fields,
		validation.Field(&lg.Name, rules.NotEmpty, validation.RuneLength(1, 100)),
		validation.Field(&lg.Slug, rules.NotEmpty, validation.RuneLength(22, 64)),
		validation.Field(&lg.Status, validation.Required),
		validation.Field(&lg.TenantID, rules.NotEmpty),
		validation.Field(&lg.CreatedBy, rules.NotEmpty),
		validation.Field(&lg.GroupCurrency, validation.Required),
		// Mirrors the frontend cap on the matching field for Locations
		// (frontend/src/features/locations/schemas.ts, 200 chars). Empty
		// string is the unset value, so no NotEmpty.
		validation.Field(&lg.Description, validation.RuneLength(0, 200)),
		validation.Field(&lg.HiddenSections),
	)

	return validation.ValidateStructWithContext(ctx, lg, fields...)
}

// IsActive returns true if the group is in the active state.
func (lg *LocationGroup) IsActive() bool {
	return lg.Status == LocationGroupStatusActive
}

// HidesSection reports whether the group hides section for its members.
func (lg *LocationGroup) HidesSection(section GroupSection) bool {
	return lg.HiddenSections.Contains(section)
}

// GenerateGroupSlug creates a cryptographically random, URL-safe slug
// of at least 22 characters (base64url-encoded 16 random bytes = 22 chars).
func GenerateGroupSlug() (string, error) {
	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}
