package backoffice_test

import (
	"os"
	"testing"

	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/services"
)

// TestMain lowers the bcrypt cost of the backup codes the MFA service
// hashes, ten per enrollment, for this test binary. Production callers are
// unaffected.
func TestMain(m *testing.M) {
	services.SetBackupCodeBcryptCostForTesting(nil, bcrypt.MinCost)
	os.Exit(m.Run())
}
