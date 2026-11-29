package up_test

import (
	"errors"
	"fmt"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/internal/command"
	"go.5x5.cz/inventario/cmd/inventario/db/migrate/up"
	"go.5x5.cz/inventario/schema/migrations/migrator"
)

// A deploy wrapper retries `migrate up` on the generic failure status and
// stops on the two statuses of a refusal a retry cannot change. The mapping
// follows the classification wherever it sits in the chain, since MigrateUp
// wraps the refusal before the command sees it.
func TestWithRefusalExitCode(t *testing.T) {
	cause := errors.New("ptah refused")
	tests := []struct {
		name string
		err  error
		want int
	}{
		{name: "success", err: nil, want: 0},
		{name: "transient failure", err: errors.New("failed to connect to database"), want: command.ExitCodeFailure},
		{name: "dirty migration", err: errors.Join(migrator.ErrDirtyMigration, cause), want: up.ExitCodeDirtyMigration},
		{
			name: "wrapped dirty migration",
			err:  fmt.Errorf("migrate up: %w", errors.Join(migrator.ErrDirtyMigration, cause)),
			want: up.ExitCodeDirtyMigration,
		},
		{name: "history mismatch", err: errors.Join(migrator.ErrMigrationHistoryMismatch, cause), want: up.ExitCodeMigrationHistoryMismatch},
		{
			name: "wrapped history mismatch",
			err:  fmt.Errorf("migrate up: %w", errors.Join(migrator.ErrMigrationHistoryMismatch, cause)),
			want: up.ExitCodeMigrationHistoryMismatch,
		},
		{
			name: "gap",
			err:  errors.Join(migrator.ErrMigrationGap, migrator.ErrMigrationHistoryMismatch),
			want: up.ExitCodeMigrationHistoryMismatch,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			got := up.WithRefusalExitCode(tt.err)

			c.Assert(command.ExitCodeFor(got), qt.Equals, tt.want)
			if tt.err == nil {
				c.Assert(got, qt.IsNil)
				return
			}
			c.Assert(got, qt.ErrorIs, tt.err)
			c.Assert(got.Error(), qt.Equals, tt.err.Error())
		})
	}
}

// The statuses are a contract with the deploy wrappers (scripts/migrate.sh,
// the chart's migrate init container, k8s/), which compare them as literals.
func TestExitCodesAreStable(t *testing.T) {
	c := qt.New(t)

	c.Assert(command.ExitCodeFailure, qt.Equals, 1)
	c.Assert(up.ExitCodeDirtyMigration, qt.Equals, 3)
	c.Assert(up.ExitCodeMigrationHistoryMismatch, qt.Equals, 4)
}
