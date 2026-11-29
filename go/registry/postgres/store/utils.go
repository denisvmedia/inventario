package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"
	"github.com/jmoiron/sqlx"
)

// RollbackOrCommit ends tx: it rolls back when err is set and commits
// otherwise, returning the error of whichever it ran.
//
// A transaction begun with a context is rolled back by database/sql as soon
// as that context is done, so the rollback on the error path may find the
// transaction already over. That is reported as sql.ErrTxDone and is not an
// error here. On the commit path it is: the work did not persist, and the
// caller has to hear about it.
//
// Callers that defer it must assign the result to a named error result, or
// the commit error is lost after the function has returned success.
func RollbackOrCommit(tx *sqlx.Tx, err error) error {
	if err != nil {
		if rbErr := tx.Rollback(); rbErr != nil && !errors.Is(rbErr, sql.ErrTxDone) {
			return rbErr
		}
		return nil
	}
	return tx.Commit()
}

func setRole(ctx context.Context, tx *sqlx.Tx, role string) error {
	// PostgreSQL doesn't allow parameterized role names, so we use string formatting
	// Role names are controlled by the application, so this is safe
	query := fmt.Sprintf("SET LOCAL ROLE = %s", role)
	_, err := tx.ExecContext(ctx, query)
	if err != nil {
		return errxtrace.Wrap("failed to set role", err, errx.Attrs("role", role))
	}
	return nil
}

func setBackgroundWorkerRole(ctx context.Context, tx *sqlx.Tx) error {
	return setRole(ctx, tx, backgroundWorkerRole)
}

func setAdminRole(ctx context.Context, tx *sqlx.Tx) error {
	return setRole(ctx, tx, "inventario_admin")
}

// The roles a transaction switches to. The isolation policies bind appRole,
// the role of every user and group transaction; the policies of
// backgroundWorkerRole allow every row, and inventario_admin bypasses RLS.
const (
	appRole              = "inventario_app"
	backgroundWorkerRole = "inventario_background_worker"
)

// The settings the RLS policies read through get_current_tenant_id(),
// get_current_user_id() and get_current_group_id().
const (
	tenantIDSetting = "app.current_tenant_id"
	userIDSetting   = "app.current_user_id"
	groupIDSetting  = "app.current_group_id"
)

// sessionSetting is one transaction-local setting the RLS policies read. The
// name is one of the constants above, never input.
type sessionSetting struct {
	name  string
	value string
}

// quoteSessionValue returns value as an SQL string literal for SET. SET takes
// no parameters, so the value has to be part of the statement text, and this
// function is what keeps it inside its literal:
//
//   - Within '...' only a quote that is not doubled ends the literal. Every
//     quote in value is doubled, so the first lone quote is the closing one
//     added here. No encoding PostgreSQL supports uses the quote byte inside
//     a multibyte character.
//   - When standard_conforming_strings is off, a backslash escapes the next
//     character, and in client encodings such as SJIS or GBK a backslash byte
//     can be the second byte of a character. A value that contains the byte
//     is refused, so neither can change where the literal ends.
//   - A NUL byte ends the query text on the wire, and no setting can hold one,
//     so it is refused too.
//
// A semicolon, a comment or a dollar quote inside the literal stays part of
// the value: PostgreSQL splits the statements after it has read the literal.
// The IDs are UUIDs in practice; the rules above do not depend on that.
func quoteSessionValue(name, value string) (string, error) {
	if strings.IndexByte(value, '\\') >= 0 || strings.IndexByte(value, 0) >= 0 {
		return "", errxtrace.Wrap("refused session context value", ErrInvalidSessionValue, errx.Attrs("setting", name))
	}
	return "'" + strings.ReplaceAll(value, "'", "''") + "'", nil
}

// sessionContextSQL returns the statements that set up the RLS session context
// of a transaction, joined into one string: SET LOCAL ROLE when role is not
// empty, then SET LOCAL of each setting. pgx sends an Exec without arguments
// with the simple protocol in every query exec mode, so the statements reach
// PostgreSQL in one round trip and run in the order given. The string must run
// after BEGIN: outside a transaction block the statements form an implicit
// transaction of their own, SET LOCAL ends with it, and the statements after
// it run as the login role with no context. The first statement that fails
// skips the rest and aborts the transaction. role is one of this package's
// constants.
func sessionContextSQL(role string, settings ...sessionSetting) (string, error) {
	statements := make([]string, 0, len(settings)+1)
	if role != "" {
		statements = append(statements, "SET LOCAL ROLE = "+role)
	}
	for _, setting := range settings {
		literal, err := quoteSessionValue(setting.name, setting.value)
		if err != nil {
			return "", err
		}
		statements = append(statements, "SET LOCAL "+setting.name+" = "+literal)
	}
	return strings.Join(statements, "; "), nil
}

// beginTxWithSessionContext begins a transaction under role with settings
// set. A value sessionContextSQL refuses begins nothing.
func beginTxWithSessionContext(ctx context.Context, dbx *sqlx.DB, role string, settings ...sessionSetting) (*sqlx.Tx, error) {
	query, err := sessionContextSQL(role, settings...)
	if err != nil {
		return nil, err
	}

	tx, err := dbx.BeginTxx(ctx, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to begin transaction", err)
	}

	if _, err := tx.ExecContext(ctx, query); err != nil {
		_ = tx.Rollback()
		return nil, errxtrace.Wrap("failed to set session context", err)
	}

	return tx, nil
}

func beginTxWithTenantAndUser(ctx context.Context, dbx *sqlx.DB, userID, tenantID string) (*sqlx.Tx, error) {
	if userID == "" {
		return nil, ErrUserIDRequired
	}

	return beginTxWithSessionContext(ctx, dbx, appRole,
		sessionSetting{name: tenantIDSetting, value: tenantID},
		sessionSetting{name: userIDSetting, value: userID},
	)
}

func beginServiceTx(ctx context.Context, dbx *sqlx.DB) (*sqlx.Tx, error) {
	tx, err := dbx.BeginTxx(ctx, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to begin transaction", err)
	}

	err = setBackgroundWorkerRole(ctx, tx)
	if err != nil {
		tx.Rollback()
		return nil, errxtrace.Wrap("failed to set background worker role", err)
	}

	return tx, nil
}

// beginAdminTx begins a transaction that has SET LOCAL ROLE to
// inventario_admin. That role carries the BYPASSRLS attribute, so RLS
// policies are skipped entirely for the duration of the transaction —
// the cross-tenant admin surfaces (#1787) need to read and write rows
// in every tenant regardless of the per-tenant isolation policies.
//
// Crucially, BYPASSRLS lives ONLY on inventario_admin, never on
// inventario_app: a plain app request is still bound by the
// tenant-isolation policies because it never assumes this role. The
// override is scoped to the transaction by SET LOCAL ROLE and is
// reset automatically on commit or rollback.
func beginAdminTx(ctx context.Context, dbx *sqlx.DB) (*sqlx.Tx, error) {
	tx, err := dbx.BeginTxx(ctx, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to begin transaction", err)
	}

	err = setAdminRole(ctx, tx)
	if err != nil {
		tx.Rollback()
		return nil, errxtrace.Wrap("failed to set admin role", err)
	}

	return tx, nil
}

func beginTxWithTenantAndGroup(ctx context.Context, dbx *sqlx.DB, tenantID, groupID string) (*sqlx.Tx, error) {
	if tenantID == "" {
		return nil, ErrTenantIDRequired
	}
	if groupID == "" {
		return nil, ErrGroupIDRequired
	}

	return beginTxWithSessionContext(ctx, dbx, appRole,
		sessionSetting{name: tenantIDSetting, value: tenantID},
		sessionSetting{name: groupIDSetting, value: groupID},
	)
}

// generateID generates a new UUID string
func generateID() string {
	return uuid.New().String()
}

// DoAsBackgroundWorker runs fn inside a transaction that has SET LOCAL ROLE
// to inventario_background_worker, committing on nil return and rolling back
// otherwise. It is the public entry point for cross-table maintenance that
// legitimately needs to bypass the tenant-scoped RLS policies on
// inventario_app (group purge, housekeeping sweeps, etc.). New callers
// should be rare; prefer per-registry methods where possible.
func DoAsBackgroundWorker(ctx context.Context, dbx *sqlx.DB, fn func(context.Context, *sqlx.Tx) error) (err error) {
	tx, err := beginServiceTx(ctx, dbx)
	if err != nil {
		return errxtrace.Wrap("failed to begin background-worker transaction", err)
	}
	defer func() {
		if rbErr := RollbackOrCommit(tx, err); rbErr != nil && err == nil {
			err = errxtrace.Wrap("failed to finish background-worker transaction", rbErr)
		}
	}()

	if err = fn(ctx, tx); err != nil {
		return errxtrace.Wrap("background-worker operation failed", err)
	}
	return nil
}

// DoAsBackgroundWorkerInGroup runs fn like DoAsBackgroundWorker, with the
// tenant and the group of the session set, so get_current_tenant_id() and
// get_current_group_id() return them inside fn. The policies of the worker
// role still allow every row: the settings scope helper functions, not the
// rows fn sees.
func DoAsBackgroundWorkerInGroup(ctx context.Context, dbx *sqlx.DB, tenantID, groupID string, fn func(context.Context, *sqlx.Tx) error) (err error) {
	if tenantID == "" {
		return ErrTenantIDRequired
	}
	if groupID == "" {
		return ErrGroupIDRequired
	}

	tx, err := beginTxWithSessionContext(ctx, dbx, backgroundWorkerRole,
		sessionSetting{name: tenantIDSetting, value: tenantID},
		sessionSetting{name: groupIDSetting, value: groupID},
	)
	if err != nil {
		return errxtrace.Wrap("failed to begin background-worker transaction", err)
	}
	defer func() {
		if rbErr := RollbackOrCommit(tx, err); rbErr != nil && err == nil {
			err = errxtrace.Wrap("failed to finish background-worker transaction", rbErr)
		}
	}()

	if err = fn(ctx, tx); err != nil {
		return errxtrace.Wrap("background-worker operation failed", err)
	}
	return nil
}

// DoAsAdmin runs fn inside a transaction that has SET LOCAL ROLE to
// inventario_admin (a BYPASSRLS role), committing on nil return and
// rolling back otherwise. It is the entry point for the cross-tenant
// system-admin surfaces (#1787): listing every tenant's groups,
// loading a group/tenant/user detail row in another tenant, editing a
// group's membership as a system administrator, etc.
//
// Why a dedicated role rather than `SET LOCAL row_security = off`:
// Postgres raises SQLSTATE 42501 ("query would be affected by
// row-level security policy") when a query that WOULD be filtered by
// an RLS policy runs with row_security=off under a role that can
// neither own the table nor bypass RLS. inventario_app and
// inventario_background_worker are both non-bypass roles, so the old
// admin code tripped 42501 on every PostgreSQL deployment. Switching
// the active role to inventario_admin — which has BYPASSRLS — makes
// the cross-tenant reads/writes succeed without weakening the
// per-tenant isolation that normal inventario_app traffic relies on.
//
// New callers should be rare and gated behind the back-office plane.
func DoAsAdmin(ctx context.Context, dbx *sqlx.DB, fn func(context.Context, *sqlx.Tx) error) (err error) {
	tx, err := beginAdminTx(ctx, dbx)
	if err != nil {
		return errxtrace.Wrap("failed to begin admin transaction", err)
	}
	defer func() {
		if rbErr := RollbackOrCommit(tx, err); rbErr != nil && err == nil {
			err = errxtrace.Wrap("failed to finish admin transaction", rbErr)
		}
	}()

	if err = fn(ctx, tx); err != nil {
		return errxtrace.Wrap("admin operation failed", err)
	}
	return nil
}

// DoAsGroup runs fn inside a transaction under the application role with the
// tenant and group of the session set, so the tables' row-level security
// policies limit fn to that group, committing on nil return and rolling back
// otherwise. It serves cross-table reads of one group's rows that no single
// registry owns, such as the group's failed jobs (#1307). Callers still
// filter by group in their queries: a role that owns the tables, as in the
// test databases, is not bound by the policies.
func DoAsGroup(ctx context.Context, dbx *sqlx.DB, tenantID, groupID string, fn func(context.Context, *sqlx.Tx) error) (err error) {
	tx, err := beginTxWithTenantAndGroup(ctx, dbx, tenantID, groupID)
	if err != nil {
		return errxtrace.Wrap("failed to begin group transaction", err)
	}
	defer func() {
		if rbErr := RollbackOrCommit(tx, err); rbErr != nil && err == nil {
			err = errxtrace.Wrap("failed to finish group transaction", rbErr)
		}
	}()

	if err = fn(ctx, tx); err != nil {
		return errxtrace.Wrap("group operation failed", err)
	}
	return nil
}
