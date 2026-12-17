package models

import (
	"context"
	"database/sql/driver"
	"encoding/json"
	"fmt"

	"github.com/jellydator/validation"
)

// RestoreStatus represents the status of a restore operation
type RestoreStatus string

const (
	RestoreStatusPending   RestoreStatus = "pending"
	RestoreStatusRunning   RestoreStatus = "running"
	RestoreStatusCompleted RestoreStatus = "completed"
	RestoreStatusFailed    RestoreStatus = "failed"
)

var (
	_ validation.Validatable            = (*RestoreOperation)(nil)
	_ validation.ValidatableWithContext = (*RestoreOperation)(nil)
	_ TenantGroupAwareIDable            = (*RestoreOperation)(nil)
	_ json.Marshaler                    = (*RestoreOperation)(nil)
	_ json.Unmarshaler                  = (*RestoreOperation)(nil)
)

// RestoreOptions contains options for the restore operation. A restore always
// brings back the file contents the archive holds, so there is no option for
// it; an include_file_data attribute in a request or in a stored row is
// ignored.
type RestoreOptions struct {
	Strategy string `json:"strategy"`
	DryRun   bool   `json:"dry_run"`
}

// Value implements driver.Valuer so RestoreOptions can be written to a
// JSONB column. INSERT/UPDATE round-trips encode the struct as JSON.
func (r RestoreOptions) Value() (driver.Value, error) {
	return json.Marshal(r)
}

// Scan implements sql.Scanner so SELECT queries can hydrate the JSONB
// `options` column back into the struct. Without this, list / detail
// queries 500 with `unsupported Scan, storing driver.Value type []uint8
// into type *models.RestoreOptions`.
func (r *RestoreOptions) Scan(value any) error {
	if value == nil {
		*r = RestoreOptions{}
		return nil
	}
	switch v := value.(type) {
	case []byte:
		return json.Unmarshal(v, r)
	case string:
		return json.Unmarshal([]byte(v), r)
	default:
		return fmt.Errorf("cannot scan %T into RestoreOptions", value)
	}
}

func (r RestoreOptions) Validate() error {
	return ErrMustUseValidateWithContext
}

func (r RestoreOptions) ValidateWithContext(ctx context.Context) error {
	fields := make([]*validation.FieldRules, 0)

	fields = append(fields,
		validation.Field(&r.Strategy, validation.Required, validation.In(
			"full_replace",
			"merge_add",
			"merge_update",
		)),
	)

	return validation.ValidateStructWithContext(ctx, &r, fields...)
}

// RestoreOperation represents a restore operation performed on an export
//
// Enable RLS for multi-tenant isolation
//ptah:schema:rls:enable table="restore_operations" comment="Enable RLS for multi-tenant restore operation isolation"
//ptah:schema:rls:policy name="restore_operation_isolation" table="restore_operations" for="ALL" to="inventario_app" using="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''" with_check="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND group_id = get_current_group_id() AND get_current_group_id() IS NOT NULL AND get_current_group_id() != ''" comment="Ensures restore operations can only be accessed and modified by their tenant and group with required contexts"
//ptah:schema:rls:policy name="restore_operation_background_worker_access" table="restore_operations" for="ALL" to="inventario_background_worker" using="true" with_check="true" comment="Allows background workers to access all restore operations for processing"

//ptah:schema:table name="restore_operations"
type RestoreOperation struct {
	//ptah:embedded mode="inline"
	TenantGroupAwareEntityID
	//ptah:schema:field name="export_id" type="TEXT" not_null="true" foreign="exports(id)" foreign_key_name="fk_restore_operation_export"
	ExportID string `json:"export_id" db:"export_id"`
	//ptah:schema:field name="description" type="TEXT" not_null="true"
	Description string `json:"description" db:"description"`
	//ptah:schema:field name="status" type="TEXT" not_null="true"
	Status RestoreStatus `json:"status" db:"status" userinput:"false"`
	//ptah:schema:field name="options" type="JSONB" not_null="true"
	Options RestoreOptions `json:"options" db:"options"`
	//ptah:schema:field name="created_date" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedDate PTimestamp `json:"created_date" db:"created_date" userinput:"false"`
	//ptah:schema:field name="started_date" type="TIMESTAMP"
	StartedDate PTimestamp `json:"started_date" db:"started_date" userinput:"false"`
	//ptah:schema:field name="completed_date" type="TIMESTAMP"
	CompletedDate PTimestamp `json:"completed_date" db:"completed_date" userinput:"false"`
	//ptah:schema:field name="error_message" type="TEXT"
	ErrorMessage string `json:"error_message" db:"error_message" userinput:"false"`

	// Statistics
	//ptah:schema:field name="location_count" type="INTEGER" default="0"
	LocationCount int `json:"location_count" db:"location_count" userinput:"false"`
	//ptah:schema:field name="area_count" type="INTEGER" default="0"
	AreaCount int `json:"area_count" db:"area_count" userinput:"false"`
	//ptah:schema:field name="commodity_count" type="INTEGER" default="0"
	CommodityCount int `json:"commodity_count" db:"commodity_count" userinput:"false"`
	//ptah:schema:field name="image_count" type="INTEGER" default="0"
	ImageCount int `json:"image_count" db:"image_count" userinput:"false"`
	//ptah:schema:field name="invoice_count" type="INTEGER" default="0"
	InvoiceCount int `json:"invoice_count" db:"invoice_count" userinput:"false"`
	//ptah:schema:field name="manual_count" type="INTEGER" default="0"
	ManualCount int `json:"manual_count" db:"manual_count" userinput:"false"`
	//ptah:schema:field name="file_count" type="INTEGER" default="0"
	FileCount int `json:"file_count" db:"file_count" userinput:"false"`
	//ptah:schema:field name="binary_data_size" type="BIGINT" default="0"
	BinaryDataSize int64 `json:"binary_data_size" db:"binary_data_size" userinput:"false"`
	//ptah:schema:field name="error_count" type="INTEGER" default="0"
	ErrorCount int `json:"error_count" db:"error_count" userinput:"false"`
	// DiscardedAt is when an operator discarded the failed restore (#1307).
	// The row stays, with its error, until its export is deleted.
	//ptah:schema:field name="discarded_at" type="TIMESTAMP"
	DiscardedAt PTimestamp `json:"-" db:"discarded_at" userinput:"false"`
	// HeartbeatAt is the last time the worker running the restore said it is
	// alive. The claim sets it and the worker renews it while the
	// restore runs; a restore whose heartbeat stops is taken for dead.
	//ptah:schema:field name="heartbeat_at" type="TIMESTAMP"
	HeartbeatAt PTimestamp `json:"-" db:"heartbeat_at" userinput:"false"`

	// Related steps (not stored in DB, loaded separately)
	Steps []RestoreStep `json:"steps,omitempty" db:"-"`
}

// RestoreOperationIndexes defines performance indexes for the restore_operations table
type RestoreOperationIndexes struct {
	// Unique index for the immutable UUID (deduplication key for import/restore)
	//ptah:schema:index name="idx_restore_operations_uuid" fields="uuid" unique="true" table="restore_operations"
	_ int

	// Index for tenant-based queries
	//ptah:schema:index name="idx_restore_operations_tenant_id" fields="tenant_id" table="restore_operations"
	_ int

	// Composite index for tenant + status queries
	//ptah:schema:index name="idx_restore_operations_tenant_status" fields="tenant_id,status" table="restore_operations"
	_ int

	// Composite index for tenant + export queries
	//ptah:schema:index name="idx_restore_operations_tenant_export" fields="tenant_id,export_id" table="restore_operations"
	_ int

	// Composite index for tenant+group RLS-filtered queries (e.g. list-by-group)
	//ptah:schema:index name="idx_restore_operations_tenant_group" fields="tenant_id,group_id" table="restore_operations"
	_ int
}

func NewRestoreOperationFromUserInput(restoreOperation *RestoreOperation) RestoreOperation {
	result := *restoreOperation

	// Clean up any fields that should not be set by the client using the generic function
	SanitizeUserInput(&result)

	// Set specific values that are not zero but should be set by the system
	result.CreatedDate = PNow()
	result.Status = RestoreStatusPending

	return result
}

func (*RestoreOperation) Validate() error {
	return ErrMustUseValidateWithContext
}

func (r *RestoreOperation) ValidateWithContext(ctx context.Context) error {
	fields := make([]*validation.FieldRules, 0)

	fields = append(fields,
		validation.Field(&r.ExportID, validation.Required),
		validation.Field(&r.Description, validation.Required, validation.RuneLength(1, 500)),
		validation.Field(&r.Status, validation.Required),
		validation.Field(&r.Options),
		validation.Field(&r.ErrorMessage, validation.RuneLength(0, 2000)),
	)

	return validation.ValidateStructWithContext(ctx, r, fields...)
}

func (r *RestoreOperation) MarshalJSON() ([]byte, error) {
	type Alias RestoreOperation
	tmp := *r
	return json.Marshal(Alias(tmp))
}

func (r *RestoreOperation) UnmarshalJSON(data []byte) error {
	type Alias RestoreOperation
	aux := &struct {
		*Alias
	}{
		Alias: (*Alias)(r),
	}
	return json.Unmarshal(data, &aux)
}
