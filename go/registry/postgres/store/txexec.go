package store

import (
	"context"
	"fmt"
	"iter"
	"strings"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	sqlb "github.com/huandu/go-sqlbuilder"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/internal/typekit"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

type TxExecutor[T any] struct {
	tx    *sqlx.Tx
	table TableName
}

func NewTxRegistry[T any](tx *sqlx.Tx, table TableName) *TxExecutor[T] {
	return &TxExecutor[T]{
		tx:    tx,
		table: table,
	}
}

func (r *TxExecutor[T]) Scan(ctx context.Context) iter.Seq2[T, error] {
	return func(yield func(T, error) bool) {
		query := fmt.Sprintf("SELECT %s FROM %s", Columns[T](), r.table)

		rows, err := r.tx.QueryxContext(ctx, query)
		if err != nil {
			var zero T
			yield(zero, err)
			return
		}
		defer rows.Close()

		for rows.Next() {
			var entity T
			err := rows.StructScan(&entity)
			if !yield(entity, err) {
				return
			}
		}

		if err := rows.Err(); err != nil {
			var zero T
			yield(zero, err)
			return
		}
	}
}

func (r *TxExecutor[T]) ScanByField(ctx context.Context, field FieldValue) iter.Seq2[T, error] {
	return func(yield func(T, error) bool) {
		query := fmt.Sprintf("SELECT %s FROM %s WHERE %s = $1", Columns[T](), r.table, field.Field)

		rows, err := r.tx.QueryxContext(ctx, query, field.Value)
		if err != nil {
			var zero T
			yield(zero, err)
			return
		}
		defer rows.Close()

		for rows.Next() {
			var entity T
			err := rows.StructScan(&entity)
			if !yield(entity, err) {
				return
			}
		}

		if err := rows.Err(); err != nil {
			var zero T
			yield(zero, err)
			return
		}
	}
}

// ScanByFieldIn returns an iterator over entities whose field matches any of
// the values, in one query. The alternative — a query per value — costs a
// round trip each, and when the caller is already iterating something else it
// costs a second connection for the whole walk.
//
// sqlx.In expands the placeholder list and Rebind converts it to the driver's
// dialect, so this does not depend on array support.
func (r *TxExecutor[T]) ScanByFieldIn(ctx context.Context, field string, values []string) iter.Seq2[T, error] {
	return func(yield func(T, error) bool) {
		if len(values) == 0 {
			return
		}

		query, args, err := sqlx.In(fmt.Sprintf("SELECT %s FROM %s WHERE %s IN (?)", Columns[T](), r.table, field), values)
		if err != nil {
			var zero T
			yield(zero, err)
			return
		}

		rows, err := r.tx.QueryxContext(ctx, r.tx.Rebind(query), args...)
		if err != nil {
			var zero T
			yield(zero, err)
			return
		}
		defer rows.Close()

		for rows.Next() {
			var entity T
			err := rows.StructScan(&entity)
			if !yield(entity, err) {
				return
			}
		}

		if err := rows.Err(); err != nil {
			var zero T
			yield(zero, err)
			return
		}
	}
}

// ExistsByFieldIn reports whether any row matches one of the values. The
// database stops at the first match, and nothing is scanned into a struct.
func (r *TxExecutor[T]) ExistsByFieldIn(ctx context.Context, field string, values []string) (bool, error) {
	if len(values) == 0 {
		return false, nil
	}

	query, args, err := sqlx.In(
		fmt.Sprintf("SELECT EXISTS (SELECT 1 FROM %s WHERE %s IN (?))", r.table, field),
		values,
	)
	if err != nil {
		return false, errxtrace.Wrap("failed to build the exists query", err)
	}

	var exists bool
	if err := r.tx.QueryRowxContext(ctx, r.tx.Rebind(query), args...).Scan(&exists); err != nil {
		return false, errxtrace.Wrap("failed to check existence", err)
	}
	return exists, nil
}

// ClaimByStatus moves a row from one status to another and reports whether
// this caller is the one that moved it. The condition is in the UPDATE, so
// the database decides the winner — two callers racing for the same row get
// one true and one false rather than both proceeding.
//
// The alternative, a read followed by an unconditional write, has a window
// between the two in which the other caller reads the same value (#2472).
func (r *TxExecutor[T]) ClaimByStatus(ctx context.Context, id, from, to string) (bool, error) {
	query := fmt.Sprintf("UPDATE %s SET status = $1 WHERE id = $2 AND status = $3", r.table)

	res, err := r.tx.ExecContext(ctx, query, to, id, from)
	if err != nil {
		return false, errxtrace.Wrap("failed to claim row", err)
	}
	affected, err := res.RowsAffected()
	if err != nil {
		return false, errxtrace.Wrap("failed to read rows affected on claim", err)
	}
	return affected == 1, nil
}

// Insert writes entity as a new row. A row with timestamps gets them from
// StampCreated first (see models.CreateStamper), so on success entity holds
// the row as written. Insert assigns no id: the caller sets it, and an entity
// with an empty one gets ErrIDRequired.
func (r *TxExecutor[T]) Insert(ctx context.Context, entity *T) error {
	if idable, ok := any(entity).(models.IDable); ok && idable.GetID() == "" {
		return errxtrace.Classify(ErrIDRequired)
	}
	stampCreated(entity, time.Now())

	var fields []string
	var placeholders []string
	params := make(map[string]any)

	err := typekit.ExtractDBFields(*entity, &fields, &placeholders, params)
	if err != nil {
		return errxtrace.Wrap("failed to extract fields", err)
	}

	query := fmt.Sprintf(
		"INSERT INTO %s (%s) VALUES (%s)",
		r.table,
		strings.Join(fields, ", "),
		strings.Join(placeholders, ", "),
	)

	// slog.Info("Inserting entity", "query", query, "params", must.Must(json.Marshal(params)))

	_, err = sqlx.NamedExecContext(ctx, r.tx, query, params)
	if err != nil {
		return errxtrace.Wrap("failed to insert entity", err)
	}

	return nil
}

// UpdateByField writes entity over the rows that match field. It writes the
// timestamps entity carries and maintains none: the repositories' Update
// methods call StampUpdated first (see models.UpdateStamper).
func (r *TxExecutor[T]) UpdateByField(ctx context.Context, field FieldValue, entity any) error {
	var fields []string
	var placeholders []string
	params := make(map[string]any)

	err := typekit.ExtractDBFields(entity, &fields, &placeholders, params)
	if err != nil {
		return errxtrace.Wrap("failed to extract fields", err)
	}

	// Convert fields to update format
	var updateFields []string
	for _, fieldName := range fields {
		updateFields = append(updateFields, fmt.Sprintf("%s = :%s", fieldName, fieldName))
	}

	query := fmt.Sprintf(
		"UPDATE %s SET %s WHERE %s = :entity_field_value",
		r.table,
		strings.Join(updateFields, ", "),
		field.Field,
	)
	params["entity_field_value"] = field.Value

	_, err = sqlx.NamedExecContext(ctx, r.tx, query, params)
	if err != nil {
		return errxtrace.Wrap("failed to update entity", err)
	}

	return nil
}

func (r *TxExecutor[T]) ScanOneByField(ctx context.Context, field FieldValue, entity *T) error {
	query := fmt.Sprintf("SELECT %s FROM %s WHERE %s = $1 LIMIT 1", Columns[T](), r.table, field.Field)

	rows, err := r.tx.QueryxContext(ctx, query, field.Value)
	if err != nil {
		return err
	}
	defer rows.Close()

	if !rows.Next() {
		// Next() returns false for both an empty result AND a mid-query
		// error (conn drop, statement_timeout firing before the first
		// row, decode failure). Surface the real error instead of masking
		// it as ErrNotFound — mirrors the rows.Err() guard the multi-row
		// Scan/ScanByField iterators carry (#2123). Without this a
		// transient DB fault on a Get(id) becomes a misleading 404, and a
		// delete-guard could treat an existing row as absent.
		if err := rows.Err(); err != nil {
			return err
		}
		return ErrNotFound
	}

	err = rows.StructScan(entity)
	if err != nil {
		return err
	}

	return nil
}

// ScanOneByFields scans the first row whose columns equal every field, or
// returns ErrNotFound. The field names are written into the SQL text and must
// come from code; only the values are passed as arguments.
func (r *TxExecutor[T]) ScanOneByFields(ctx context.Context, field []FieldValue, entity *T) error {
	if len(field) == 0 {
		// An empty WHERE would match any row of the table.
		return errxtrace.Wrap("ScanOneByFields needs at least one field", registry.ErrInvalidInput)
	}

	sb := sqlb.PostgreSQL.NewSelectBuilder().Select(Columns[T]()).From(string(r.table))
	for _, f := range field {
		sb.Where(sb.Equal(f.Field, f.Value))
	}
	query, args := sb.Limit(1).Build()

	rows, err := r.tx.QueryxContext(ctx, query, args...)
	if err != nil {
		return err
	}
	defer rows.Close()

	if !rows.Next() {
		// Next() returns false for both an empty result AND a mid-query
		// error (conn drop, statement_timeout firing before the first
		// row, decode failure). Surface the real error instead of masking
		// it as ErrNotFound — mirrors the rows.Err() guard the multi-row
		// Scan/ScanByField iterators carry (#2123). Without this a
		// transient DB fault on a Get(id) becomes a misleading 404, and a
		// delete-guard could treat an existing row as absent.
		if err := rows.Err(); err != nil {
			return err
		}
		return ErrNotFound
	}

	err = rows.StructScan(entity)
	if err != nil {
		return err
	}

	return nil
}

func (r *TxExecutor[T]) DeleteByField(ctx context.Context, field FieldValue) error {
	query := fmt.Sprintf("DELETE FROM %s WHERE %s = $1", r.table, field.Field)

	_, err := r.tx.ExecContext(ctx, query, field.Value)
	if err != nil {
		return errxtrace.Wrap("failed to delete entity", err)
	}

	return nil
}

func (r *TxExecutor[T]) Count(ctx context.Context) (int, error) {
	var count int

	query := fmt.Sprintf("SELECT COUNT(*) FROM %s", r.table)
	err := r.tx.QueryRowxContext(ctx, query).Scan(&count)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count entities", err)
	}

	return count, nil
}
