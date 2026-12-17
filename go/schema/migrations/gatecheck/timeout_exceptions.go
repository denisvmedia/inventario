package gatecheck

// TimeoutExceptions lists the up migrations whose timeout directives
// Migrations Lint accepts as they are, keyed by file name, with the reason as
// the value: a file without `-- +ptah lock_timeout=` or
// `-- +ptah statement_timeout=`, or one that states a value above the 3s and
// 30s the generator writes. One migration per entry; the entry is the record
// that the file was read and the longer or unbounded wait accepted.
//
// scripts/generate-migration.sh writes both directives at those values into
// every migration except one that runs outside a transaction
// (`-- +ptah no_transaction`). Such a file holds a concurrent index build,
// which the 30s statement timeout would cancel on a large table, and it needs
// an entry here. So does any statement expected to run longer than 30s, such
// as a plain index build on a large table: the timeout fails it with SQLSTATE
// 57014, which the migrator does not retry.
//
// The gate checks only the migrations a pull request adds, so the migrations
// already merged without the directives need no entry.
func TimeoutExceptions() map[string]string {
	return map[string]string{}
}
