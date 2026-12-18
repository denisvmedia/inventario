// Package backoffice exposes a thin service layer over
// BackofficeUserRegistry for the Phase 1 CLI (issue #1785). Kept
// intentionally narrow: only what the bootstrap subcommand needs. Phase
// 2 (HTTP login) and Phase 3 (admin surface) will grow this package
// rather than retrofitting more behaviour onto the registry itself.
package backoffice

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"strings"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// Service wraps BackofficeUserRegistry with the business-rule logic
// the bootstrap CLI needs (password hashing, idempotent "already
// exists" detection, fresh-deployment refusal-unless-force).
type Service struct {
	factorySet   *registry.FactorySet
	cleanup      func() error
	blacklist    services.TokenBlacklister
	blacklistTTL time.Duration
}

// NewService constructs a Service backed by the postgres registry.
// dbConfig.Validate already rejects non-postgres DSNs (memory://,
// file://, etc.), so by the time control reaches the registry lookup
// the DSN is guaranteed to be postgres. Mirrors services/admin.NewService.
//
// Error messages NEVER include the raw DSN — a back-office service that
// shells up the DSN on a "unknown scheme" surface would leak any
// embedded credentials (postgres://user:password@host) into logs and
// the operator's terminal scrollback (carries Phase 1 deferred review
// comment cid 3292613050). The DSN scheme alone is safe to surface and
// is enough to disambiguate the failure mode.
func NewService(dbConfig *shared.DatabaseConfig) (*Service, error) {
	if err := dbConfig.Validate(); err != nil {
		return nil, errxtrace.Wrap("database configuration error", err)
	}

	registryFunc, ok := registry.GetRegistry(dbConfig.DBDSN)
	if !ok {
		return nil, errors.New("unsupported database type in DSN (expected postgres://)")
	}

	factorySet, err := registryFunc(registry.Config(dbConfig.DBDSN))
	if err != nil {
		return nil, errxtrace.Wrap("failed to create registry factory set", err)
	}

	return &Service{
		factorySet: factorySet,
		cleanup:    nil,
	}, nil
}

// Close releases the underlying database connections, if any. Safe to
// call on a service constructed without a cleanup hook.
func (s *Service) Close() error {
	if s.cleanup != nil {
		return s.cleanup()
	}
	return nil
}

// BootstrapRequest carries the inputs to Service.Bootstrap.
type BootstrapRequest struct {
	Email    string
	Name     string
	Role     models.BackofficeRole
	Password string // optional; auto-generated when empty
	Force    bool   // allow creating an additional user when the table is non-empty
	// Ensure relaxes the fresh-deployment refusal for non-interactive
	// provisioning (the Helm init-data Job, #1967). When an operator already
	// exists under a DIFFERENT email than this request's, the default behaviour
	// is to refuse unless Force is passed (so an interactive operator can't
	// silently accumulate a sprawl of back-office users). A provisioning Job,
	// however, only wants to guarantee "at least one operator exists" and must
	// NOT red-line just because the existing operator was seeded with a
	// different email. With Ensure=true that case is treated as a success no-op:
	// the existing operator is reported back (BootstrapResult.EnsuredExisting)
	// and no second row is created. Ensure is strictly additive — it never
	// creates an extra operator and never weakens the interactive Force gate;
	// it only converts the count>0/!Force refusal into a benign exit-0 for
	// callers that opt in. Distinct from Force: Force ADDS another operator,
	// Ensure leaves the existing one untouched — and because they are opposites,
	// Bootstrap rejects a request that sets BOTH (a fail-closed guard against a
	// provisioning Job accidentally creating a second operator). See
	// BootstrapResult.
	Ensure bool
	// MFAEnforced controls the new operator's MFAEnforced column. nil keeps
	// the secure default (true): the operator must enrol TOTP via
	// `inventario backoffice mfa setup` before the login handler will issue a
	// session token (a no-secret MFAEnforced=true row gets the 501
	// fail-closed response). Demo/preview auto-provisioning passes a non-nil
	// false so the seeded operator can sign in with password only — there is
	// no interactive terminal on a Helm Job to copy a TOTP enrolment URL, and
	// forcing MFA there reproduces the demo lockout #1967 warns about.
	MFAEnforced *bool
}

// BootstrapResult captures the outcome of a Bootstrap call.
type BootstrapResult struct {
	User              *models.BackofficeUser
	GeneratedPassword string // populated only when the caller did NOT supply Password
	AlreadyExisted    bool   // true when an existing user with the same email was found (idempotent re-run)
	// EnsuredExisting is true when Ensure=true short-circuited the count>0/!Force
	// refusal: a back-office operator already exists (under any email) and the
	// caller only wanted to guarantee one exists, so nothing was created. User
	// carries the existing operator that satisfied the guarantee when one could
	// be fetched; it MAY be nil if the operator could not be re-listed (e.g. a
	// concurrent delete between the count and the list), so the CLI must NOT
	// dereference User on this branch. Distinct from AlreadyExisted, which means
	// the SAME email was already present (an idempotent same-email re-run).
	EnsuredExisting bool
}

// validateBootstrapRequest normalizes and validates the request fields shared
// by every Bootstrap path, returning the trimmed email/name and the resolved
// role. Extracted from Bootstrap to keep that function under the gocyclo budget.
//
// The Force/Ensure mutual-exclusion check lives here so the contradiction is
// rejected up front, before any registry read or write: Force ADDS an operator
// even when the table is non-empty, while Ensure's contract is to leave any
// existing operator UNTOUCHED. Setting both is a config/env mistake (e.g. a Job
// inheriting a stray --force); failing closed prevents it from silently creating
// a second operator via the force gate — the "never creates an extra" promise
// Ensure makes.
func validateBootstrapRequest(req BootstrapRequest) (validatedBootstrap, error) {
	if req.Force && req.Ensure {
		return validatedBootstrap{}, errors.New("Force and Ensure are mutually exclusive (Force adds an operator; Ensure leaves any existing operator untouched)")
	}

	email := strings.TrimSpace(req.Email)
	if email == "" {
		return validatedBootstrap{}, errors.New("email is required")
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		return validatedBootstrap{}, errors.New("name is required")
	}
	role := req.Role
	if role == "" {
		role = models.BackofficeRolePlatformAdmin
	}
	if !role.IsValid() {
		return validatedBootstrap{}, fmt.Errorf("invalid role %q (must be one of: support_agent, platform_admin)", string(role))
	}
	return validatedBootstrap{email: email, name: name, role: role}, nil
}

// validatedBootstrap holds the normalized, validated inputs shared by every
// Bootstrap path (the trimmed email/name and the resolved role).
type validatedBootstrap struct {
	email string
	name  string
	role  models.BackofficeRole
}

// Bootstrap creates the first (or, with --force, an additional) back-
// office user. The contract is:
//
//   - If a row already exists with the supplied email, return
//     AlreadyExisted=true with no error and no mutation. The CLI maps
//     this to "ℹ️  user already exists" + exit 0 so re-running the
//     command is safe.
//   - Else, if at least one back-office user already exists AND the
//     caller did not pass Force:
//   - With Ensure=true, return EnsuredExisting=true with no error and
//     no mutation. A provisioning Job (#1967) only wants "an operator
//     exists"; it must not red-line because the existing operator was
//     seeded with a different email. The CLI maps this to an
//     informational "operator already exists; nothing to do" + exit 0.
//   - Without Ensure, refuse with a fail-closed error. The CLI surfaces
//     this with a hint to pass --force (interactive safety net).
//   - Else, generate (or accept) a password, bcrypt it at DefaultCost
//     (matching models.User.SetPassword), and insert the row.
//
// Pre-existence is checked by email FIRST (idempotency) and only then
// by global count (force gate). Order matters: re-running the same
// invocation should never trip the force gate.
func (s *Service) Bootstrap(ctx context.Context, req BootstrapRequest) (*BootstrapResult, error) {
	if s.factorySet == nil || s.factorySet.BackofficeUserRegistry == nil {
		return nil, errors.New("backoffice user registry not configured")
	}

	v, err := validateBootstrapRequest(req)
	if err != nil {
		return nil, err
	}
	email, name, role := v.email, v.name, v.role

	// 1. Idempotency check by email. GetByEmail is case-insensitive at
	// the registry layer, so re-running with the same email in a
	// different case still hits the existing row.
	existing, lookupErr := s.factorySet.BackofficeUserRegistry.GetByEmail(ctx, email)
	switch {
	case lookupErr == nil:
		return &BootstrapResult{User: existing, AlreadyExisted: true}, nil
	case errors.Is(lookupErr, registry.ErrBackofficeUserNotFound):
		// expected — fall through to count + insert
	default:
		return nil, errxtrace.Wrap("failed to check existing backoffice user", lookupErr)
	}

	// 2. Force gate. A non-nil result (or error) short-circuits Bootstrap;
	// a nil/nil pair means "proceed to create".
	if gateResult, gateErr := s.applyForceGate(ctx, req); gateErr != nil || gateResult != nil {
		return gateResult, gateErr
	}

	// 3. Password: explicit or generated. Generated passwords are
	// returned to the CLI so the operator can copy them once; the
	// service never stores or logs the plaintext.
	password := req.Password
	var generated string
	if password == "" {
		gp, genErr := generatePassword()
		if genErr != nil {
			return nil, errxtrace.Wrap("failed to generate password", genErr)
		}
		password = gp
		generated = gp
	}

	if err := models.ValidatePassword(password); err != nil {
		return nil, errxtrace.Wrap("password validation failed", err)
	}

	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	if err != nil {
		return nil, errxtrace.Wrap("failed to bcrypt password", err)
	}

	user := models.BackofficeUser{
		Email:        email,
		Name:         name,
		PasswordHash: string(hash),
		Role:         role,
		IsActive:     true,
		MFAEnforced:  resolveMFAEnforced(req.MFAEnforced),
	}

	// Run the model's full validation (length caps, EmailPattern match)
	// before handing the row to the registry. The registry's
	// validateCommonBackofficeFields only checks "not empty" + role
	// membership, so without this an invocation like
	// `--email "not-an-email"` would round-trip cleanly. Mirrors
	// services/admin.Service.CreateUser.
	if err := user.ValidateWithContext(ctx); err != nil {
		return nil, errxtrace.Wrap("user validation failed", err)
	}

	created, err := s.factorySet.BackofficeUserRegistry.Create(ctx, user)
	if err != nil {
		// A concurrent caller could have inserted the same email
		// between our idempotency check and this Create. Surface
		// the canonical "already exists" sentinel so the CLI can
		// render the same friendly message either way.
		if errors.Is(err, registry.ErrBackofficeEmailAlreadyExists) {
			refetched, refErr := s.factorySet.BackofficeUserRegistry.GetByEmail(ctx, email)
			if refErr == nil {
				return &BootstrapResult{User: refetched, AlreadyExisted: true}, nil
			}
		}
		return nil, errxtrace.Wrap("failed to create backoffice user", err)
	}

	return &BootstrapResult{
		User:              created,
		GeneratedPassword: generated,
	}, nil
}

// applyForceGate enforces the fresh-deployment refusal that protects against
// silently accumulating back-office operators. It is reached only after the
// same-email idempotency check has missed, so any existing row is necessarily a
// DIFFERENT operator. The return contract is:
//
//   - (nil, nil)    → proceed to create (Force, or an empty table).
//   - (result, nil) → short-circuit Bootstrap with this result. The only such
//     case is the Ensure-mode no-op (EnsuredExisting), which never creates a
//     second row.
//   - (nil, err)    → short-circuit with an error: a Count failure, or the
//     interactive count>0/!Force/!Ensure refusal.
//
// Extracted from Bootstrap to keep that function under the gocyclo budget; the
// branching here is the gate's entire decision table.
func (s *Service) applyForceGate(ctx context.Context, req BootstrapRequest) (*BootstrapResult, error) {
	if req.Force {
		return nil, nil
	}

	// Counting is cheap on a tiny table; a transaction is overkill for a CLI run
	// that has no concurrent writer.
	count, countErr := s.factorySet.BackofficeUserRegistry.Count(ctx)
	if countErr != nil {
		return nil, errxtrace.Wrap("failed to count existing backoffice users", countErr)
	}
	if count == 0 {
		return nil, nil
	}

	// An operator already exists under a different email.
	if req.Ensure {
		// Ensure mode (provisioning Jobs, #1967): the caller only wants to
		// guarantee an operator exists. Treat as a benign no-op instead of the
		// interactive fail-closed refusal — never create a second row.
		return &BootstrapResult{
			User:            firstExistingOperator(ctx, s.factorySet.BackofficeUserRegistry),
			EnsuredExisting: true,
		}, nil
	}
	return nil, fmt.Errorf("a backoffice user already exists; pass --force to add another (current count: %d)", count)
}

// firstExistingOperator returns one existing back-office operator for the
// Ensure-mode no-op return, or nil if none can be fetched. It is best-effort:
// the EnsuredExisting branch is reached only after Count reported > 0, but a
// concurrent delete (or a List error) can still leave the list empty, so the
// caller must treat a nil result as "exists but unidentified" rather than a
// contradiction. Errors are swallowed deliberately — the guarantee ("an
// operator exists") was already satisfied by the count; failing to also name it
// must not turn a successful no-op into a CLI failure.
func firstExistingOperator(ctx context.Context, reg registry.BackofficeUserRegistry) *models.BackofficeUser {
	users, err := reg.List(ctx)
	if err != nil || len(users) == 0 {
		return nil
	}
	return users[0]
}

// resolveMFAEnforced collapses the optional MFAEnforced override into a
// concrete column value. nil keeps the secure default (true): a freshly
// bootstrapped operator must run `inventario backoffice mfa setup` before they
// can sign in — the login flow returns 501 (`backoffice.mfa_not_implemented`)
// while MFAEnforced=true but no secret row exists, matching the schema default.
// A non-nil false (demo/preview auto-provisioning) provisions a password-only
// operator that can sign in without TOTP enrolment — see BootstrapRequest.
func resolveMFAEnforced(override *bool) bool {
	if override != nil {
		return *override
	}
	return true
}

// nowInUTC returns the current time in UTC. Tiny helper so MFA code
// paths don't sprinkle `time.Now().UTC()` calls everywhere.
func nowInUTC() time.Time {
	return time.Now().UTC()
}

// generatePassword produces a strong random password the CLI prints
// once to stdout. 18 bytes of base64 = 24 ASCII chars with mixed-case
// + digits, comfortably above models.ValidatePassword's length
// requirement.
//
// The "Aa1" suffix is load-bearing: a 24-char random base64 string has
// a non-trivial probability of missing at least one of the upper /
// lower / digit character classes models.ValidatePassword requires.
// The suffix is what guarantees the validation check passes — not a
// safety net for an unlikely draw.
func generatePassword() (string, error) {
	buf := make([]byte, 18)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(buf) + "Aa1", nil
}
