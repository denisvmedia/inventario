// Command gatecheck runs the Migrations Lint checks Ptah cannot enforce
// itself; see package gatecheck.
package main

import (
	"os"

	"go.5x5.cz/inventario/schema/migrations/gatecheck"
)

func main() {
	os.Exit(gatecheck.Run(os.Args[1:], os.Stdout, os.Stderr))
}
