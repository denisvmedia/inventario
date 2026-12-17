// Package wildcards breaks every rule TestRegistrySource_NamesSelectedColumns
// enforces, so the test can show that the scan reports each one. It is never
// compiled.
package wildcards

// SELECT * in a comment is not SQL the registry runs.

func queries(tx tx, sb builder) {
	_ = "SELECT count(*), EXISTS (SELECT 1 FROM files) FROM tags WHERE note <> '*'"
	_ = `SELECT id FROM files /* RETURNING * */`
	_ = `SELECT * FROM files WHERE id = $1`
	_ = `UPDATE tags
		SET slug = $1
		WHERE id = $2 RETURNING *`
	_ = "SELECT id FROM files WHERE size > $1 * 1024"
	_ = "SELECT f.* FROM files f JOIN file_links l ON l.file_id = f.id"
	sb.Select("*")
	tx.CreateWithPrepare()
	tx.prepareLocal()
	tx.PrepareContext(nil, "SELECT id FROM files")
	when.In(location) // the shape of time.Time.In, which is let through
	sb.In("type", "a", "b")
	sb.NotIn("group_id", ids...)
	sqlx.In("SELECT id FROM files WHERE id IN (?)", ids)
}
