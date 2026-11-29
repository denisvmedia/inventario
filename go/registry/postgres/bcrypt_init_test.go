package postgres_test

import (
	"fmt"
	"os"
	"strings"
	"testing"

	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/internal/pgtest"
	"go.5x5.cz/inventario/internal/utcclock"
	"go.5x5.cz/inventario/models"
)

// TestMain does four things for this suite.
//
// It lowers the bcrypt cost factor used by models.User.SetPassword. These
// tests seed users to exercise RLS / recursive-delete / group-purger paths;
// at production bcrypt.DefaultCost each fixture costs ~80ms (~800ms with
// -race).
//
// It pins UTC, because the binary under test pins it in main and otherwise
// these tests measure the developer's time zone rather than the code (#2594).
//
// It stops whatever PostgreSQL the suite started. This is the package that
// covers row-level security and the SQL the memory registry never runs, and
// all of it skipped unless POSTGRES_TEST_DSN was set — so it ran in one CI
// lane and nowhere else. skipIfNoPostgreSQL now asks pgtest, which honours
// that variable when it is set and otherwise starts an embedded server on
// first use (#1953).
//
// It fails the run on a statement with a wildcard select list that the
// shared pool ran while no test was watching it (see selectListGuard). A
// statement a test runs fails that test instead.
func TestMain(m *testing.M) {
	utcclock.Pin()
	models.SetBcryptCostForTesting(nil, bcrypt.MinCost)

	code := m.Run()
	if stray := sharedSelectListGuard.strayReports(); len(stray) > 0 {
		fmt.Fprintf(os.Stderr, "FAIL: statements with a wildcard select list ran while no test watched the shared pool:\n%s\n",
			strings.Join(stray, "\n\n"))
		code = 1
	}
	pgtest.Stop()
	os.Exit(code)
}
