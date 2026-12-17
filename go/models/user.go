package models

import (
	"context"
	"encoding/json"
	"errors"
	"sync"
	"sync/atomic"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/jellydator/validation"
	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/models/rules"
)

// bcryptCost is the cost factor used by SetPassword. In production it is
// bcrypt.DefaultCost (10, ~80ms per hash). Tests lower it to bcrypt.MinCost
// (4, ~1ms per hash) via SetBcryptCostForTesting; under `go test -race` the
// difference scales by ~10x, which is the only reason the apiserver test
// package stays under the 10-minute per-binary panic timeout.
//
// Stored as atomic.Int32 because SetPassword can run from many goroutines
// concurrently (HTTP handlers under load, parallel test cases) while a
// single TestMain / t.Cleanup writes the override; the race detector
// flags the plain-int form, and atomic load/store keeps the contract
// (production = DefaultCost when no override is in effect) while making
// `go test -race` clean.
//
// The default value is seeded lazily by newBcryptCost (called at package
// init via a var initializer) rather than an init() function so we can
// keep `gochecknoinits` happy.
var bcryptCost = newBcryptCost()

func newBcryptCost() *atomic.Int32 {
	v := new(atomic.Int32)
	v.Store(int32(bcrypt.DefaultCost))
	return v
}

// testingCleanup is the minimal subset of *testing.T (and *testing.B) that
// SetBcryptCostForTesting needs — just t.Cleanup(func()). Accepting an
// interface instead of *testing.T lets this function live in production
// code without dragging the `testing` package into production builds or
// registering `-test.*` flags on the process-global flag set.
type testingCleanup interface {
	Cleanup(func())
}

// SetBcryptCostForTesting overrides the package-level bcrypt cost used by
// SetPassword for the duration of the test (or TestMain). Restores the
// previous value via t.Cleanup so a single test that opts in to MinCost
// doesn't leak the override into other tests in the same package. Pass
// nil for `t` from a TestMain that wants the override to persist for the
// whole binary run.
//
// `cost` is clamped to [bcrypt.MinCost, bcrypt.MaxCost] (4..31) so the
// int->int32 store is safe; bcrypt itself rejects anything outside
// MinCost..MaxCost at GenerateFromPassword time, so clamping here is
// strictly defensive against an overflow in the atomic store.
func SetBcryptCostForTesting(t testingCleanup, cost int) {
	switch {
	case cost < bcrypt.MinCost:
		cost = bcrypt.MinCost
	case cost > bcrypt.MaxCost:
		cost = bcrypt.MaxCost
	}
	orig := bcryptCost.Load()
	bcryptCost.Store(int32(cost))
	if t != nil {
		t.Cleanup(func() { bcryptCost.Store(orig) })
	}
}

var (
	_ validation.Validatable            = (*User)(nil)
	_ validation.ValidatableWithContext = (*User)(nil)
	_ TenantAwareIDable                 = (*User)(nil)
	_ json.Marshaler                    = (*User)(nil)
	_ json.Unmarshaler                  = (*User)(nil)
)

// Enable RLS for multi-tenant isolation
//ptah:schema:rls:enable table="users" comment="Enable RLS for multi-tenant user isolation"
//ptah:schema:rls:policy name="user_isolation" table="users" for="ALL" to="inventario_app" using="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND id = get_current_user_id() AND get_current_user_id() IS NOT NULL AND get_current_user_id() != ''" with_check="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND id = get_current_user_id() AND get_current_user_id() IS NOT NULL AND get_current_user_id() != ''" comment="Ensures users can only access and modify their own data within their tenant with required contexts"
//ptah:schema:rls:policy name="user_background_worker_access" table="users" for="ALL" to="inventario_background_worker" using="true" with_check="true" comment="Allows background workers to access all users for processing"

//ptah:schema:table name="users"
type User struct {
	//ptah:embedded mode="inline"
	TenantAwareEntityID
	//ptah:schema:field name="email" type="TEXT" not_null="true"
	Email string `json:"email" db:"email"`
	//ptah:schema:field name="password_hash" type="TEXT" not_null="true"
	PasswordHash string `json:"-" db:"password_hash" userinput:"false"`
	//ptah:schema:field name="name" type="TEXT" not_null="true"
	Name string `json:"name" db:"name"`
	//ptah:schema:field name="is_active" type="BOOLEAN" not_null="true" default="true"
	IsActive bool `json:"is_active" db:"is_active"`
	// PendingEmailVerification is true while an inactive account waits only
	// for its owner to confirm the email address: self-registration in open
	// mode sets it. Confirming the address activates such an account and
	// clears the flag. An account without the flag (deactivated by an
	// administrator, or waiting for approval) stays inactive when its address
	// is confirmed, and gets no new verification link. Every administrative
	// change of IsActive clears the flag through SetActive, and a move to
	// another tenant clears it. Only Create sets it: UserRegistry.Update
	// keeps a cleared flag cleared.
	//ptah:schema:field name="pending_email_verification" type="BOOLEAN" not_null="true" default="false"
	PendingEmailVerification bool `json:"-" db:"pending_email_verification" userinput:"false"`
	//ptah:schema:field name="last_login_at" type="TIMESTAMP"
	LastLoginAt *time.Time `json:"last_login_at" db:"last_login_at" userinput:"false"`
	// DefaultGroupID is the user's preferred landing group after login.
	// Nullable: when unset, the login flow falls back to "first group the user
	// created, else first group they were invited to" (#1263). ON DELETE SET NULL
	// so removing a group silently clears the preference instead of blocking the delete.
	//ptah:schema:field name="default_group_id" type="TEXT" foreign="location_groups(id)" foreign_key_name="fk_user_default_group" on_delete="SET NULL"
	DefaultGroupID *string `json:"default_group_id" db:"default_group_id"`
	// AvatarPath is the blob key of the user's profile photo, or nil when they
	// have none and the UI falls back to their initials (#1382).
	//
	// The key lives under the user's tenant and ends in a revision number and a
	// random suffix (`t/<tenant>/avatars/<user>/3-a1b2c3d4e5f6.jpg`; a photo
	// with a flat `avatars/<user>/...` key works the same). Replacing a
	// photo writes a new key rather than overwriting one, so nothing has to
	// reason about cache headers to make the new picture show up, and a tenant
	// move copies the photo to a new key under the new tenant.
	//
	// Not user input: it is set by the avatar endpoints, which decide the key
	// after validating and re-encoding what was uploaded. A client that could
	// choose it could point a user's avatar at any object in the bucket.
	//ptah:schema:field name="avatar_path" type="TEXT"
	AvatarPath *string `json:"avatar_path" db:"avatar_path" userinput:"false"`
	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time `json:"created_at" db:"created_at" userinput:"false"`
	//ptah:schema:field name="updated_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	UpdatedAt time.Time `json:"updated_at" db:"updated_at" userinput:"false"`

	// IsSystemAdmin is a transient wire-only field reflecting the user's
	// entry in `system_admin_grants` (#1784). It is NEVER persisted on the
	// users row — the privilege lives in the grant table. Handlers that
	// emit a /auth/me-style payload (the authenticated user reading their
	// own identity) populate it from `SystemAdminGrantRegistry.Exists`
	// before encoding; the FE uses it as an advisory hint to gate sidebar
	// and route visibility. NOTE: since #1785 the /admin/* surface lives
	// behind the back-office plane, which this flag has nothing to do with —
	// no frontend consumer remains (#2475). The flag stays on the wire
	// because the grant it reflects is still real: impersonationTargetGuard
	// refuses to borrow the identity of a user who holds one.
	//
	// Persistence safety: there is no `//ptah:schema:field` annotation
	// so the migration generator never re-adds the column, and the `db:"-"`
	// tag tells sqlx to skip the field in both SELECT and INSERT/UPDATE,
	// so this stays purely in-memory. A caller that smuggles `true` here
	// gains nothing — Go authorization paths never read the field; they
	// all consult the grant registry directly.
	IsSystemAdmin bool `json:"is_system_admin" db:"-" userinput:"false"`

	// HasPassword is a transient wire-only field reflecting whether the
	// user has a non-empty password_hash. OAuth-only accounts (#1394)
	// have an empty hash until they explicitly set one from the FE; the
	// FE branches on this to render "Set a password" instead of "Change
	// password". Same posture as IsSystemAdmin — no migrator annotation,
	// `db:"-"` so sqlx skips it. Populated by handlers that emit a
	// /auth/me-style payload before encoding.
	HasPassword bool `json:"has_password" db:"-" userinput:"false"`

	// AvatarURL is a transient wire-only field: a signed URL the browser can
	// load the profile photo from without the bearer token (#1382). Empty when
	// the user has no photo. Handlers that emit a /auth/me-style payload mint
	// it for the request's session; it is never stored, so it has no
	// migrator annotation and `db:"-"`, like HasPassword.
	AvatarURL string `json:"avatar_url,omitempty" db:"-" userinput:"false"`
}

// HasPasswordSet reports whether the user has a non-empty password hash.
// OAuth-only accounts (#1394) start with an empty hash; callers stamping
// the wire-only HasPassword flag use this to compute the value.
func (u *User) HasPasswordSet() bool {
	return u.PasswordHash != ""
}

// PostgreSQL-specific indexes for users
type UserIndexes struct {
	// Unique index for the immutable UUID (deduplication key for import/restore)
	//ptah:schema:index name="idx_users_uuid" fields="uuid" unique="true" table="users"
	_ int

	// Unique index for email within tenant
	//ptah:schema:index name="users_tenant_email_idx" fields="tenant_id,email" unique="true" table="users"
	_ int

	// Index for tenant lookups
	//ptah:schema:index name="users_tenant_idx" fields="tenant_id" table="users"
	_ int

	// Index for active users
	//ptah:schema:index name="users_active_idx" fields="is_active" table="users"
	_ int
}

func (*User) Validate() error {
	return ErrMustUseValidateWithContext
}

func (u *User) ValidateWithContext(ctx context.Context) error {
	fields := make([]*validation.FieldRules, 0)

	fields = append(fields,
		validation.Field(&u.Email, rules.NotEmpty, validation.RuneLength(1, 255), validation.Match(EmailPattern)),
		validation.Field(&u.Name, UserNameRules()...),
		validation.Field(&u.TenantID, rules.NotEmpty),
	)

	return validation.ValidateStructWithContext(ctx, u, fields...)
}

// UserNameMaxLength is the most characters (Unicode code points) a user's
// name may have.
const UserNameMaxLength = 100

// UserNameRules are the rules a user's name follows: not blank, at most
// UserNameMaxLength characters, and one line of text without control
// characters (a name needs no tab or line break). User.ValidateWithContext
// applies them to Name; a request that sets a name checks it with them
// before it touches the database.
func UserNameRules() []validation.Rule {
	return []validation.Rule{rules.NotEmpty, validation.RuneLength(1, UserNameMaxLength), rules.NoControlCharacters}
}

// SetPassword hashes and sets the user's password.
//
// The password is run through ValidatePassword first so the same complexity
// rules (length, upper/lower/digit) are enforced everywhere a password is
// persisted — including admin tooling and seed data, which previously bypassed
// the rules and could store weak credentials.
func (u *User) SetPassword(password string) error {
	if err := ValidatePassword(password); err != nil {
		return err
	}

	hashedPassword, err := bcrypt.GenerateFromPassword([]byte(password), int(bcryptCost.Load()))
	if err != nil {
		return err
	}
	bcryptRuns.Add(1)

	u.PasswordHash = string(hashedPassword)
	return nil
}

// CheckPassword verifies if the provided password matches the user's password.
//
// An account without a password (OAuth-only, #1394) matches nothing, but it
// still pays a bcrypt comparison: bcrypt rejects an empty hash at once, and a
// fast "Invalid credentials" would tell such an account apart from an
// unknown email and from an account with a password, which both pay one.
func (u *User) CheckPassword(password string) bool {
	if u.PasswordHash == "" {
		EqualizePasswordTiming(password)
		return false
	}
	err := bcrypt.CompareHashAndPassword([]byte(u.PasswordHash), []byte(password))
	// A malformed hash fails before any hashing, so only a match or a
	// mismatch counts as work.
	if err == nil || errors.Is(err, bcrypt.ErrMismatchedHashAndPassword) {
		bcryptRuns.Add(1)
	}
	return err == nil
}

// bcryptRuns counts the bcrypt computations SetPassword, CheckPassword and
// EqualizePasswordTiming run, each at the cost of the hash involved. Nothing
// in production reads it.
var bcryptRuns atomic.Int64

// BcryptRunsForTesting returns how many bcrypt computations SetPassword,
// CheckPassword and EqualizePasswordTiming have run in this process. A test
// compares it before and after a request to check that two answers a caller
// must not tell apart paid the same hashing work. The count is process-wide,
// so such a test must not run in parallel with tests that hash passwords.
func BcryptRunsForTesting() int64 {
	return bcryptRuns.Load()
}

// dummyHashes caches one bcrypt hash per cost factor. bcrypt is deliberately
// slow, so EqualizePasswordTiming must not generate a hash per call — that
// would cost roughly twice what it is equalizing against. Keyed by cost
// because SetBcryptCostForTesting can change it while the process runs.
var dummyHashes sync.Map

// EqualizePasswordTiming spends what CheckPassword would have spent, for a
// caller that has no user to check.
//
// Login answers "no such email" and "wrong password" with the same body and
// the same status, but only the second one ran bcrypt — and at DefaultCost
// that is ~80ms of difference anyone can measure. The gap turns an
// indistinguishable response into an email-enumeration oracle (#2246). Call
// this on the path that skipped the real comparison.
//
// The result is intentionally discarded: there is nothing to learn from
// comparing a password against a hash of something else. Only the time
// matters.
func EqualizePasswordTiming(password string) {
	cost := bcryptCost.Load()
	hash, ok := dummyHashes.Load(cost)
	if !ok {
		// The plaintext is irrelevant — bcrypt's work depends only on the
		// cost factor. A generation failure means the cost is out of
		// range, which cannot happen for a value SetPassword accepts; drop
		// the equalization rather than panicking inside a login handler.
		generated, err := bcrypt.GenerateFromPassword([]byte("inventario-timing-equalizer"), int(cost))
		if err != nil {
			return
		}
		hash, _ = dummyHashes.LoadOrStore(cost, generated)
	}
	bcryptRuns.Add(1)
	_ = bcrypt.CompareHashAndPassword(hash.([]byte), []byte(password))
}

// PasswordMaxBytes is the longest password, in bytes of UTF-8, that bcrypt
// can hash. A letter outside ASCII takes two bytes or more, so a password in
// Czech or Russian reaches the limit in fewer than 72 characters.
const PasswordMaxBytes = 72

// ValidatePassword validates a password without setting it
func ValidatePassword(password string) error {
	if utf8.RuneCountInString(password) < 8 {
		return validation.NewError("validation_password_too_short", "password must be at least 8 characters long")
	}

	// bcrypt refuses to hash more than 72 bytes, so a longer password could
	// never be stored.
	if len(password) > PasswordMaxBytes {
		return validation.NewError("validation_password_too_long", "password must be at most 72 bytes long")
	}

	// The letters and digits of any script count, so Ж, ž and ٣ qualify as
	// well as A, z and 3.
	var hasUpper, hasLower, hasDigit bool
	for _, r := range password {
		hasUpper = hasUpper || unicode.IsUpper(r)
		hasLower = hasLower || unicode.IsLower(r)
		hasDigit = hasDigit || unicode.IsDigit(r)
	}
	switch {
	case !hasUpper:
		return validation.NewError("validation_password_no_uppercase", "password must contain at least one uppercase letter")
	case !hasLower:
		return validation.NewError("validation_password_no_lowercase", "password must contain at least one lowercase letter")
	case !hasDigit:
		return validation.NewError("validation_password_no_digit", "password must contain at least one digit")
	}
	return nil
}

// AwaitsEmailConfirmation reports whether confirming the email address is
// the only step left before the account is active: the account is inactive,
// waits for the confirmation, and has never signed in.
func (u *User) AwaitsEmailConfirmation() bool {
	return !u.IsActive && u.PendingEmailVerification && u.LastLoginAt == nil
}

// SetActive sets IsActive as an administrator decides it, and clears
// PendingEmailVerification: after an administrator has activated or
// deactivated the account, confirming its email address changes nothing.
func (u *User) SetActive(active bool) {
	u.IsActive = active
	u.PendingEmailVerification = false
}

// UpdateLastLogin updates the user's last login timestamp
func (u *User) UpdateLastLogin() {
	now := time.Now()
	u.LastLoginAt = &now
}

func (u *User) MarshalJSON() ([]byte, error) {
	type Alias User
	tmp := *u
	return json.Marshal(Alias(tmp))
}

func (u *User) UnmarshalJSON(data []byte) error {
	type Alias User
	aux := &struct {
		*Alias
	}{
		Alias: (*Alias)(u),
	}
	return json.Unmarshal(data, &aux)
}
