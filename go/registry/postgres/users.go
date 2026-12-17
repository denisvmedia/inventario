package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"
	sqlb "github.com/huandu/go-sqlbuilder"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

var _ registry.UserRegistry = (*UserRegistry)(nil)

type UserRegistry struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

func NewUserRegistry(dbx *sqlx.DB) *UserRegistry {
	return NewUserRegistryWithTableNames(dbx, store.DefaultTableNames)
}

func NewUserRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *UserRegistry {
	return &UserRegistry{
		dbx:        dbx,
		tableNames: tableNames,
	}
}

func (r *UserRegistry) newSQLRegistry() *store.NonRLSRepository[models.User, *models.User] {
	return store.NewSQLRegistry[models.User](r.dbx, r.tableNames.Users())
}

func (r *UserRegistry) Create(ctx context.Context, user models.User) (_ *models.User, err error) {
	if user.Email == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Email"))
	}

	if user.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	if user.TenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	// We need to handle user creation specially because of the self-referencing foreign key
	// We'll create the user with a custom implementation that handles the UserID properly

	tx, err := r.dbx.BeginTxx(ctx, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to begin transaction", err)
	}
	defer func() {
		err = errors.Join(err, store.RollbackOrCommit(tx, err))
	}()

	// Generate a new server-side ID for security (ignore any user-provided ID)
	generatedID := uuid.New().String()
	user.ID = generatedID
	if user.UUID == "" {
		user.UUID = uuid.New().String()
	}

	// The legacy users.user_id self-FK was removed by issue #1289 Gap B —
	// the row's own id column is authoritative, so nothing else to populate.

	// Check if a user with the same email already exists (within the same tenant)
	var existingUser models.User
	txReg := store.NewTxRegistry[models.User](tx, r.tableNames.Users())
	err = txReg.ScanOneByFields(ctx, []store.FieldValue{
		store.Pair("tenant_id", user.TenantID),
		store.Pair("email", user.Email),
	}, &existingUser)
	if err == nil {
		return nil, errxtrace.Classify(registry.ErrEmailAlreadyExists, errx.Attrs("email", user.Email))
	} else if !errors.Is(err, store.ErrNotFound) {
		return nil, errxtrace.Wrap("failed to check for existing user", err)
	}

	// Insert the user. Insert stamps the timestamps; a caller that sets them,
	// such as a seed that backdates an account, keeps them.
	err = txReg.Insert(ctx, &user)
	if err != nil {
		return nil, errxtrace.Wrap("failed to insert user", err)
	}

	return &user, nil
}

func (r *UserRegistry) Get(ctx context.Context, id string) (*models.User, error) {
	if id == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	var user models.User
	reg := r.newSQLRegistry()
	err := reg.ScanOneByField(ctx, store.Pair("id", id), &user)
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
				"entity_type", "User",
				"entity_id", id,
			))
		}
		return nil, errxtrace.Wrap("failed to get entity", err)
	}

	return &user, nil
}

func (r *UserRegistry) List(ctx context.Context) ([]*models.User, error) {
	var users []*models.User

	reg := r.newSQLRegistry()

	// Query the database for all users (atomic operation)
	for user, err := range reg.Scan(ctx) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list users", err)
		}
		users = append(users, &user)
	}

	return users, nil
}

func (r *UserRegistry) Update(ctx context.Context, user models.User) (*models.User, error) {
	if user.GetID() == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	if user.Email == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Email"))
	}

	if user.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	if user.TenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	reg := r.newSQLRegistry()

	// Update writes the whole row, tenant_id included. Only UserTenantMover
	// moves a user between tenants, so a write that names another tenant than
	// the row holds is refused: it either tries to move the user itself or was
	// built from a copy read before a move, and would put the user back. FOR
	// NO KEY UPDATE waits for a move in progress (the mover holds FOR UPDATE)
	// without blocking the FOR KEY SHARE that inserts referencing the user take.
	//
	// The store keeps the stored created_at and sets updated_at to now.
	// Nothing changes created_at after the insert, so the store's read before
	// the lock is as good as a read under it.
	//
	// pending_email_verification is set only at Create: a write built from a
	// copy read before an administrator cleared the flag must not set it
	// again, so a cleared flag stays cleared.
	err := reg.Update(ctx, &user, func(ctx context.Context, tx *sqlx.Tx) error {
		var storedTenantID string
		var storedPending bool
		query := fmt.Sprintf("SELECT tenant_id, pending_email_verification FROM %s WHERE id = $1 FOR NO KEY UPDATE", r.tableNames.Users())
		if err := tx.QueryRowContext(ctx, query, user.ID).Scan(&storedTenantID, &storedPending); err != nil {
			return errxtrace.Wrap("failed to lock the user", err)
		}
		if storedTenantID != user.TenantID {
			return errxtrace.Classify(registry.ErrUserTenantChanged, errx.Attrs(
				"user_id", user.ID, "tenant_id", storedTenantID, "requested_tenant_id", user.TenantID))
		}
		user.PendingEmailVerification = user.PendingEmailVerification && storedPending
		return nil
	})
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "User", "entity_id", user.GetID()))
		}
		return nil, errxtrace.Wrap("failed to update user", err)
	}

	return &user, nil
}

// UpdateFields writes the named columns in one UPDATE that matches the row by
// id and tenant, and reads the row back from the same statement. The row lock
// the UPDATE takes waits for a tenant move in progress; the move's commit then
// makes the tenant match fail instead of the write landing on a moved user.
func (r *UserRegistry) UpdateFields(ctx context.Context, user models.User, fields ...registry.UserField) (*models.User, error) {
	if err := registry.CheckUserFieldsUpdate(user, fields); err != nil {
		return nil, err
	}

	args := []any{user.ID, user.TenantID}
	sets := make([]string, 0, len(fields)+1)
	written := make(map[registry.UserField]bool, len(fields))
	for _, field := range fields {
		if written[field] {
			continue
		}
		written[field] = true
		args = append(args, userFieldValue(user, field))
		sets = append(sets, fmt.Sprintf("%s = $%d", field, len(args)))
		if field == registry.UserFieldIsActive {
			sets = append(sets, "pending_email_verification = false")
		}
	}
	args = append(args, models.DBTime(time.Now()))
	sets = append(sets, fmt.Sprintf("updated_at = $%d", len(args)))

	var stored models.User
	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`UPDATE %s SET %s WHERE id = $1 AND tenant_id = $2 RETURNING %s`,
			r.tableNames.Users(), strings.Join(sets, ", "), store.Columns[models.User]())
		err := tx.GetContext(ctx, &stored, query, args...)
		if errors.Is(err, sql.ErrNoRows) {
			return r.missedUserWrite(ctx, tx, user)
		}
		if err != nil {
			return errxtrace.Wrap("failed to update the user", err)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return &stored, nil
}

// userFieldValue is the value UpdateFields writes for field.
func userFieldValue(user models.User, field registry.UserField) any {
	switch field {
	case registry.UserFieldName:
		return user.Name
	case registry.UserFieldPasswordHash:
		return user.PasswordHash
	case registry.UserFieldLastLoginAt:
		return user.LastLoginAt
	case registry.UserFieldDefaultGroupID:
		return user.DefaultGroupID
	case registry.UserFieldAvatarPath:
		return user.AvatarPath
	case registry.UserFieldEmail:
		return user.Email
	case registry.UserFieldIsActive:
		return user.IsActive
	}
	// CheckUserFieldsUpdate refused every other field before the query.
	return nil
}

// missedUserWrite returns the error of an UpdateFields that matched no row:
// ErrNotFound when the user does not exist, ErrUserTenantChanged when they
// are in another tenant.
func (r *UserRegistry) missedUserWrite(ctx context.Context, tx *sqlx.Tx, user models.User) error {
	var storedTenantID string
	query := fmt.Sprintf("SELECT tenant_id FROM %s WHERE id = $1", r.tableNames.Users())
	err := tx.QueryRowContext(ctx, query, user.ID).Scan(&storedTenantID)
	if errors.Is(err, sql.ErrNoRows) {
		return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "User", "entity_id", user.ID))
	}
	if err != nil {
		return errxtrace.Wrap("failed to read the user's tenant", err)
	}
	return errxtrace.Classify(registry.ErrUserTenantChanged, errx.Attrs(
		"user_id", user.ID, "tenant_id", storedTenantID, "requested_tenant_id", user.TenantID))
}

func (r *UserRegistry) ActivatePendingEmailVerification(ctx context.Context, userID, email string) (bool, error) {
	if userID == "" {
		return false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}
	query := fmt.Sprintf(`UPDATE %s SET is_active = true, pending_email_verification = false, updated_at = $3
		WHERE id = $1 AND email = $2 AND NOT is_active AND pending_email_verification AND last_login_at IS NULL`,
		r.tableNames.Users())
	res, err := r.dbx.ExecContext(ctx, query, userID, email, time.Now().UTC())
	if err != nil {
		return false, errxtrace.Wrap("failed to activate the user", err)
	}
	n, err := res.RowsAffected()
	if err != nil {
		return false, errxtrace.Wrap("failed to read the activation result", err)
	}
	return n == 1, nil
}

func (r *UserRegistry) Delete(ctx context.Context, id string) error {
	if id == "" {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	reg := r.newSQLRegistry()

	err := reg.Delete(ctx, id, nil)
	if err != nil {
		return errxtrace.Wrap("failed to delete user", err)
	}

	return nil
}

func (r *UserRegistry) Count(ctx context.Context) (int, error) {
	reg := r.newSQLRegistry()

	count, err := reg.Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count users", err)
	}

	return count, nil
}

// GetByEmail returns a user by email within a tenant
func (r *UserRegistry) GetByEmail(ctx context.Context, tenantID, email string) (*models.User, error) {
	if tenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	if email == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Email"))
	}

	reg := r.newSQLRegistry()

	// Use Do to execute custom query logic
	var user models.User
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`SELECT %s FROM %s WHERE tenant_id = $1 AND email = $2`, store.Columns[models.User](), r.tableNames.Users())
		err := tx.GetContext(ctx, &user, query, tenantID, email)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
					"entity_type", "User",
					"tenant_id", tenantID,
					"email", email,
				))
			}
			return errxtrace.Wrap("failed to get user by email", err)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}

	return &user, nil
}

// ListAdminByTenant returns paginated, filtered, sorted users belonging
// to the given tenant for the `/api/v1/admin/tenants/{tenantID}/users`
// listing (#1746) along with the per-row group_membership_count
// computed from a correlated subquery on group_memberships.
//
// The endpoint crosses tenants by design — the admin caller may not be
// a member of the target tenant. The query runs inside store.DoAsAdmin,
// under the inventario_admin role, whose BYPASSRLS attribute skips the
// tenant-isolation policy on `users` and `group_memberships` for this
// transaction only. inventario_app traffic never assumes that role and
// stays RLS-enforced (see TenantRegistry.ListAdmin for the same model).
//
// Total is post-filter, pre-pagination, matching TenantRegistry.ListAdmin.
func (r *UserRegistry) ListAdminByTenant(ctx context.Context, tenantID string, opts registry.AdminUserListOptions) ([]*registry.AdminUserListItem, int, error) {
	if tenantID == "" {
		return nil, 0, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	countSB, pageSB := adminUserListQueries(r.tableNames, tenantID, opts)
	countQuery, countArgs := countSB.Build()
	pageQuery, pageArgs := pageSB.Build()

	var (
		items []*registry.AdminUserListItem
		total int
	)
	err := store.DoAsAdmin(ctx, r.dbx, func(ctx context.Context, tx *sqlx.Tx) error {
		if scanErr := tx.QueryRowContext(ctx, countQuery, countArgs...).Scan(&total); scanErr != nil {
			return errxtrace.Wrap("failed to count admin users", scanErr)
		}

		rows, err := tx.QueryxContext(ctx, pageQuery, pageArgs...)
		if err != nil {
			return errxtrace.Wrap("failed to list admin users", err)
		}
		defer rows.Close()

		for rows.Next() {
			var row struct {
				models.User
				GroupMembershipCount int `db:"_group_membership_count"`
			}
			if scanErr := rows.StructScan(&row); scanErr != nil {
				return errxtrace.Wrap("failed to scan admin user row", scanErr)
			}
			user := row.User
			items = append(items, &registry.AdminUserListItem{
				User:                 &user,
				GroupMembershipCount: row.GroupMembershipCount,
			})
		}
		if rowsErr := rows.Err(); rowsErr != nil {
			return errxtrace.Wrap("failed during admin user row iteration", rowsErr)
		}
		return nil
	})
	if err != nil {
		return nil, 0, err
	}
	return items, total, nil
}

// adminUserListQueries builds the count and the page query of
// ListAdminByTenant. Both carry the same WHERE clause, so the total describes
// the filtered set the page is cut from.
//
// The membership COUNT joins on (tenant_id, member_user_id) — the tenant
// predicate is belt-and-braces: today the user.id PK is globally unique, but
// tenant-scoping the join keeps the count honest if id-reuse-across-tenants
// ever becomes possible (e.g. a future tenant-import flow) and matches the
// (tenant_id, member_user_id) shape ListByUser uses elsewhere.
func adminUserListQueries(tables store.TableNames, tenantID string, opts registry.AdminUserListOptions) (countSB, pageSB *sqlb.SelectBuilder) {
	page := opts.Page
	if page <= 0 {
		page = 1
	}
	perPage := opts.PerPage
	if perPage <= 0 {
		perPage = 50
	}
	// A validated enum value, so the ORDER BY column never comes from the
	// request.
	sortField := opts.SortField
	if !sortField.IsValid() {
		sortField = registry.AdminUserSortEmail
	}

	from := string(tables.Users()) + " AS u"
	cond := sqlb.NewCond()
	exprs := []string{cond.Equal("u.tenant_id", tenantID)}
	if q := strings.TrimSpace(opts.Query); q != "" {
		pattern := "%" + q + "%"
		exprs = append(exprs, cond.Or(cond.ILike("u.email", pattern), cond.ILike("u.name", pattern)))
	}
	if opts.IsActive != nil {
		exprs = append(exprs, cond.Equal("u.is_active", *opts.IsActive))
	}
	where := andWhere(cond, exprs...)

	countSB = addWhere(newSelect().Select("COUNT(*)").From(from), where)

	membershipCount := newSelect().
		Select("COUNT(*)").
		From(string(tables.GroupMemberships())+" AS m").
		Where("m.member_user_id = u.id", "m.tenant_id = u.tenant_id")
	pageSB = newSelect()
	pageSB.Select(store.AliasedColumns[models.User]("u"), pageSB.BuilderAs(membershipCount, "_group_membership_count")).From(from)
	addWhere(pageSB, where)
	primary := pageSB.OrderByAsc
	if opts.SortDesc {
		primary = pageSB.OrderByDesc
	}
	primary("u." + string(sortField)).OrderByAsc("u.id")
	paginate(pageSB, (page-1)*perPage, perPage)
	return countSB, pageSB
}

// CountSessionsByUser returns the number of refresh_tokens rows for the
// user that are neither revoked nor expired. Backs the
// `active_session_count` field on the admin user-detail endpoint
// (#1746). The lookup crosses tenants intentionally — the admin caller
// may not be a member of the target user's tenant — and runs inside
// store.DoAsAdmin, under the inventario_admin (BYPASSRLS) role, so the
// refresh_tokens RLS policy is skipped for this transaction only (see
// TenantRegistry.ListAdmin for the same model).
//
// Note on the handler contract: admin handler degrades a CountSessionsByUser
// failure to 0 + a separate audit row (admin.get_user_sessions, success=false)
// rather than 500-ing the whole user-detail endpoint, so audit consumers
// must correlate by ActorID/timestamp to distinguish "genuine 0
// sessions" from "session-count registry hiccup".
func (r *UserRegistry) CountSessionsByUser(ctx context.Context, userID string) (int, error) {
	if userID == "" {
		return 0, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "UserID"))
	}

	var count int
	err := store.DoAsAdmin(ctx, r.dbx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(
			`SELECT COUNT(*) FROM %s WHERE user_id = $1 AND revoked_at IS NULL AND expires_at > $2`,
			r.tableNames.RefreshTokens(),
		)
		if scanErr := tx.QueryRowContext(ctx, query, userID, time.Now()).Scan(&count); scanErr != nil {
			return errxtrace.Wrap("failed to count active sessions", scanErr)
		}
		return nil
	})
	if err != nil {
		return 0, err
	}
	return count, nil
}

// ListByTenant returns all users for a tenant
func (r *UserRegistry) ListByTenant(ctx context.Context, tenantID string) ([]*models.User, error) {
	if tenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	var users []*models.User
	reg := r.newSQLRegistry()

	for user, err := range reg.ScanByField(ctx, store.Pair("tenant_id", tenantID)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list users by tenant", err)
		}
		users = append(users, &user)
	}

	return users, nil
}
