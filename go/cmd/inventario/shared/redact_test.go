package shared_test

import (
	"bytes"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/spf13/cobra"

	"go.5x5.cz/inventario/cmd/inventario/shared"
)

func TestRedactedDefault(t *testing.T) {
	tests := []struct {
		name, flag, value, want string
	}{
		{name: "dsn password", flag: "db-dsn", value: "postgres://app:s3cret@db:5432/inv?sslmode=require", want: "postgres://app:xxxxx@db:5432/inv?sslmode=require"},
		{name: "dsn without password", flag: "db-dsn", value: "postgres://app@db/inv", want: "postgres://app@db/inv"},
		{name: "memory dsn", flag: "db-dsn", value: "memory://", want: "memory://"},
		{name: "key-value dsn", flag: "db-dsn", value: "host=db user=app password=s3cret dbname=inv", want: "host=db user=app password=xxxxx dbname=inv"},
		{name: "redis url", flag: "csrf-redis-url", value: "redis://:s3cret@redis:6379/0", want: "redis://:xxxxx@redis:6379/0"},
		{name: "jwt secret", flag: "jwt-secret", value: "0123456789abcdef0123456789abcdef", want: shared.HiddenDefault},
		{name: "api key", flag: "ai-vision-anthropic-api-key", value: "sk-ant-x", want: shared.HiddenDefault},
		{name: "signing key", flag: "file-signing-key", value: "k", want: shared.HiddenDefault},
		{name: "token", flag: "metrics-token", value: "t", want: shared.HiddenDefault},
		{name: "password", flag: "smtp-password", value: "p", want: shared.HiddenDefault},
		{name: "empty secret", flag: "jwt-secret", value: "", want: ""},
		{name: "not a secret", flag: "refresh-token-cleanup-interval", value: "1h", want: "1h"},
		{name: "plain flag", flag: "addr", value: ":3333", want: ":3333"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			qt.New(t).Assert(shared.RedactedDefault(tt.flag, tt.value), qt.Equals, tt.want)
		})
	}
}

func TestRedactSecretDefaults_Help(t *testing.T) {
	c := qt.New(t)
	root := &cobra.Command{Use: "root"}
	var dsn string
	root.PersistentFlags().StringVar(&dsn, "db-dsn", "postgres://app:s3cret@db/inv", "Database DSN")
	sub := &cobra.Command{Use: "sub", Run: func(*cobra.Command, []string) {}}
	var secret string
	sub.Flags().StringVar(&secret, "jwt-secret", "very-secret-value-of-32-bytes!!!", "JWT secret")
	root.AddCommand(sub)

	shared.RedactSecretDefaults(root)

	var out bytes.Buffer
	sub.SetOut(&out)
	c.Assert(sub.Help(), qt.IsNil)
	help := out.String()
	c.Assert(help, qt.Not(qt.Contains), "s3cret")
	c.Assert(help, qt.Not(qt.Contains), "very-secret-value")
	c.Assert(help, qt.Contains, "postgres://app:xxxxx@db/inv")
	c.Assert(help, qt.Contains, shared.HiddenDefault)
	// The flags keep their values.
	c.Assert(dsn, qt.Equals, "postgres://app:s3cret@db/inv")
	c.Assert(secret, qt.Equals, "very-secret-value-of-32-bytes!!!")
}
