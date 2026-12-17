package generator

import (
	"context"
	"log/slog"
	"os"
	"path/filepath"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"ptah.run/config"
	"ptah.run/core/goschema"
	"ptah.run/dbschema"
	"ptah.run/engine/builtin"
	"ptah.run/migration/generator"

	"go.5x5.cz/inventario/internal/urlerr"
)

type Generator struct {
	dbURL         string
	goEntitiesDir string
	logger        *slog.Logger
}

func New(dbURL, goEntitiesDir string) (*Generator, error) {
	return &Generator{
		dbURL:         dbURL,
		goEntitiesDir: goEntitiesDir,
		logger:        slog.Default(),
	}, nil
}

func (m *Generator) SetLogger(logger *slog.Logger) *Generator {
	tmp := *m
	tmp.logger = logger
	return &tmp
}

// GenerateMigrationFiles generates timestamped migration files using Ptah's native generator
func (m *Generator) GenerateMigrationFiles(ctx context.Context, migrationName, migrationsDir string) (*generator.MigrationFiles, error) {
	m.logger.InfoContext(ctx, "Generating migration files", "schema_dir", m.goEntitiesDir, "migration_name", migrationName)

	// Ensure output directory exists
	err := os.MkdirAll(migrationsDir, 0o750)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create output directory", err)
	}

	if err := urlerr.CheckDatabaseURL(m.dbURL); err != nil {
		return nil, err
	}

	// Connect to database first
	conn, err := dbschema.ConnectToDatabase(ctx, m.dbURL)
	if err != nil {
		return nil, errxtrace.Wrap("failed to connect to database", err)
	}
	defer func() {
		err := conn.Close()
		if err != nil {
			m.logger.ErrorContext(ctx, "Failed to close database connection", "error", err)
		}
	}()

	// The runtime carries the feature services and codecs the generator
	// needs; Ptah requires one. The bundled one is what the ptah CLI uses.
	runtime, err := builtin.New()
	if err != nil {
		return nil, errxtrace.Wrap("failed to assemble the Ptah runtime", err)
	}

	// Use Ptah's native migration generator with database connection
	opts := generator.GenerateMigrationOptions{
		Runtime:       runtime,
		GoEntitiesDir: m.goEntitiesDir,
		DatabaseURL:   m.dbURL,
		DBConn:        conn,
		MigrationName: migrationName,
		OutputDir:     migrationsDir,
		// pg_trgm is provisioned by `inventario db bootstrap`, not declared to Ptah, so
		// it must be ignored here or the diff plans a DROP EXTENSION for it: Ptah treats
		// an undeclared extension present in the database as a removal. Ignoring excludes
		// it from both directions, which is what we want. See models/extensions.go.
		CompareOptions: config.WithAdditionalIgnoredExtensions("pg_trgm"),
	}

	files, err := generator.GenerateMigration(ctx, opts)
	if err != nil {
		return nil, errxtrace.Wrap("failed to generate migration files", err)
	}

	// Check if no migration was needed. Ptah returns a nil result, or one
	// carrying no pairs, when the diff came out empty.
	if files == nil || len(files.Files) == 0 {
		m.logger.InfoContext(ctx, "No schema changes detected - no migration files generated")
		return nil, nil
	}

	dir, err := os.OpenRoot(migrationsDir)
	if err != nil {
		return nil, errxtrace.Wrap("failed to open the output directory", err)
	}
	defer dir.Close()
	for _, pair := range files.Files {
		if err := m.ensureTimeoutDirectives(ctx, dir, pair); err != nil {
			return nil, err
		}
		m.logger.InfoContext(ctx, "Migration files generated", "up_file", pair.UpFile, "down_file", pair.DownFile, "version", pair.Version)
	}

	return files, nil
}

// ensureTimeoutDirectives makes both files of pair state the lock and
// statement timeouts; see [EnsureTimeoutDirectives]. It runs before
// scripts/generate-migration.sh rehashes ptah.sum, so the sum covers the
// files as they end up.
//
// Ptah writes each file into the output directory itself, so a file is named
// by its base name in dir.
func (m *Generator) ensureTimeoutDirectives(ctx context.Context, dir *os.Root, pair generator.MigrationFilePair) error {
	for _, path := range []string{pair.UpFile, pair.DownFile} {
		changed, err := ensureTimeoutDirectivesInFile(dir, filepath.Base(path))
		if err != nil {
			return err
		}
		if changed {
			m.logger.InfoContext(ctx, "Added the lock and statement timeout directives", "file", path)
		}
	}
	if pair.NoTransaction {
		m.logger.WarnContext(ctx,
			"The migration runs outside a transaction, so it states no lock or statement timeout; "+
				"Migrations Lint refuses it until gatecheck.AllowedWithoutTimeouts names its up file with the reason",
			"up_file", pair.UpFile)
	}
	return nil
}

// CheckPendingChanges checks whether there are any pending schema changes without writing
// any migration files. It runs the same diff logic as GenerateMigrationFiles but discards
// the output. Returns true if there are pending changes, false if the schema is in sync.
func (m *Generator) CheckPendingChanges(ctx context.Context) (bool, error) {
	// Use a temporary directory so we never touch the project's migrations folder.
	tmpDir, err := os.MkdirTemp("", "inventool-check-*")
	if err != nil {
		return false, errxtrace.Wrap("failed to create temp dir", err)
	}
	defer func() {
		if removeErr := os.RemoveAll(tmpDir); removeErr != nil {
			m.logger.WarnContext(ctx, "Failed to remove temp dir", "path", tmpDir, "error", removeErr)
		}
	}()

	files, err := m.GenerateMigrationFiles(ctx, "check", tmpDir)
	if err != nil {
		return false, err
	}

	return files != nil, nil
}

// GenerateSchemaSQL generates complete schema SQL from Go annotations (for preview)
// TODO: implement
func (m *Generator) GenerateSchemaSQL(ctx context.Context) ([]string, error) {
	m.logger.InfoContext(ctx, "Generating schema SQL", "schema_dir", m.goEntitiesDir)

	annotations, err := builtin.Annotations()
	if err != nil {
		return nil, errxtrace.Wrap("failed to assemble the Ptah annotations", err)
	}

	// Parse Go entities from models directory
	goSchema, err := goschema.ParseDir(annotations, m.goEntitiesDir)
	if err != nil {
		return nil, errxtrace.Wrap("failed to parse Go schema", err)
	}

	m.logger.InfoContext(ctx, "Schema parsed successfully",
		"tables", len(goSchema.Tables),
		"fields", len(goSchema.Fields),
		"indexes", len(goSchema.Indexes),
		"enums", len(goSchema.Enums),
	)

	// For now, return a simple message indicating the schema was parsed
	// The actual SQL generation is handled by Ptah's migration generator
	m.logger.InfoContext(ctx, "Use migration generation for SQL output")
	return []string{"-- Schema parsed successfully"}, nil
}
