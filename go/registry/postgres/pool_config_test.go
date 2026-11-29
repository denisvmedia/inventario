package postgres_test

import (
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5"

	"go.5x5.cz/inventario/registry/postgres"
)

// The registries' pool keeps its statements prepared whatever query exec mode
// the DSN names: the registries survive a column change in that mode
// (column_change_test.go), and the DSN parameter is not one operators can set.
func TestParsePoolConfig_KeepsStatementsPrepared(t *testing.T) {
	const dsn = "postgres://inventario@localhost:5432/inventario?sslmode=disable"

	tests := []struct {
		name string
		dsn  string
	}{
		{name: "no mode in the DSN", dsn: dsn},
		{name: "describe_exec in the DSN", dsn: dsn + "&default_query_exec_mode=describe_exec"},
		{name: "cache_describe in the DSN", dsn: dsn + "&default_query_exec_mode=cache_describe"},
		{name: "exec in the DSN", dsn: dsn + "&default_query_exec_mode=exec"},
		{name: "simple_protocol in the DSN", dsn: dsn + "&default_query_exec_mode=simple_protocol"},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			config, err := postgres.ParsePoolConfig(tt.dsn)
			c.Assert(err, qt.IsNil)
			c.Assert(config.ConnConfig.DefaultQueryExecMode, qt.Equals, pgx.QueryExecModeCacheStatement)
		})
	}
}
