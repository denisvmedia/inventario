# Variables
GO_CMD=go
BINARY_NAME=inventario
BIN_DIR=bin
FRONTEND_DIR=frontend
BACKEND_DIR=go

# Recipes assume a POSIX shell. On Windows, run `make` from Git Bash or WSL
# (see README "Windows" section) — the native `cmd.exe` is not supported.
SHELL=/bin/bash

# Version information variables
VERSION ?= $(shell git describe --tags --match 'v[0-9]*' --always --dirty 2>/dev/null || echo "dev")
COMMIT ?= $(shell git rev-parse --short HEAD 2>/dev/null || echo "unknown")
BUILD_DATE ?= $(shell date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || echo "unknown")

# Go ldflags for version injection
LDFLAGS=-X go.5x5.cz/inventario/internal/version.Version=$(VERSION) \
        -X go.5x5.cz/inventario/internal/version.Commit=$(COMMIT) \
        -X go.5x5.cz/inventario/internal/version.Date=$(BUILD_DATE)

BINARY_PATH=$(BIN_DIR)/$(BINARY_NAME)
INVENTOOL_PATH=$(BIN_DIR)/inventool

# Server configuration
SERVER_ADDR=:3333
UPLOAD_LOCATION=file://./uploads?create_dir=1
DB_DSN=memory://

# Database configuration examples
# Memory database (default)
# DB_DSN=memory://
# PostgreSQL database
# DB_DSN=postgres://postgres:password@localhost:5432/inventario

# Default target
.PHONY: all
all: build

# Wire up local git hooks (pre-commit format/lint, pre-push typecheck/i18n).
# Run once per clone. See scripts/install-hooks.sh for what gets installed.
.PHONY: install-hooks
install-hooks:
	@./scripts/install-hooks.sh

# Build everything
.PHONY: build
build: build-frontend build-backend

# Build the Go backend
.PHONY: build-backend
build-backend:
	mkdir -p $(BIN_DIR)
	cd $(BACKEND_DIR)/cmd/inventario && $(GO_CMD) build -tags with_frontend -ldflags "$(LDFLAGS)" -o ../../../$(BINARY_PATH) .

.PHONY: build-backend-nofe
build-backend-nofe:
	mkdir -p $(BIN_DIR)
	cd $(BACKEND_DIR)/cmd/inventario && $(GO_CMD) build -ldflags "$(LDFLAGS)" -o ../../../$(BINARY_PATH) .

.PHONY: build-inventool
build-inventool:
	mkdir -p $(BIN_DIR)
	cd $(BACKEND_DIR)/cmd/inventool && $(GO_CMD) build -ldflags "$(LDFLAGS)" -o ../../../$(INVENTOOL_PATH) .


# Build the React frontend (produces frontend/dist for Go's //go:embed).
# INVENTARIO_VERSION is the version the UI shows, the same one the binary
# gets through LDFLAGS.
.PHONY: build-frontend
build-frontend:
	cd $(FRONTEND_DIR) && npm install && INVENTARIO_VERSION='$(VERSION)' npm run build

# Show version information that will be injected into the binary
.PHONY: version
version:
	@echo "Version: $(VERSION)"
	@echo "Commit: $(COMMIT)"
	@echo "Build Date: $(BUILD_DATE)"

# Run the backend server
# --enable-seed-endpoint mounts the public /api/v1/seed route (used by the
# seed-db target). It is OFF by default in the binary (#2039) and must stay
# off in production; these are local dev targets, so it is safe to enable here.
.PHONY: run-backend
run-backend: build-backend
	$(BINARY_PATH) run --addr $(SERVER_ADDR) --upload-location $(UPLOAD_LOCATION) --db-dsn $(DB_DSN) --enable-seed-endpoint

# Run the backend server with PostgreSQL
.PHONY: run-backend-postgres
run-backend-postgres: build-backend
	$(BINARY_PATH) run --addr $(SERVER_ADDR) --upload-location $(UPLOAD_LOCATION) --db-dsn postgres://postgres:password@localhost:5432/inventario --enable-seed-endpoint

# Run the React frontend dev server (Vite). Proxies /api to :3333.
.PHONY: run-frontend
run-frontend:
	cd $(FRONTEND_DIR) && npm run dev

# Run both servers concurrently (for development)
.PHONY: run-dev
run-dev:
	@echo "Starting development servers..."
	$(MAKE) -j2 run-backend run-frontend

# Run Go tests (excluding PostgreSQL)
.PHONY: test-go
test-go:
	cd $(BACKEND_DIR) && $(GO_CMD) test -v $$($(GO_CMD) list ./... | grep -v '/registry/postgres')

# Run PostgreSQL registry tests
.PHONY: test-go-postgres
test-go-postgres:
	@echo "Running PostgreSQL registry tests..."
	@if [ -z "$(POSTGRES_TEST_DSN)" ]; then \
		echo "❌ POSTGRES_TEST_DSN environment variable is not set"; \
		echo "   Example: export POSTGRES_TEST_DSN='postgres://user:password@localhost:5432/inventario_test?sslmode=disable'"; \
		exit 1; \
	fi
	cd $(BACKEND_DIR) && $(GO_CMD) test -v ./registry/postgres/...

# Run all Go tests including PostgreSQL
.PHONY: test-go-all
test-go-all:
	cd $(BACKEND_DIR) && $(GO_CMD) test -v ./...

# Run React frontend unit tests (Vitest + RTL + jest-axe)
.PHONY: test-frontend
test-frontend:
	cd $(FRONTEND_DIR) && npm run test

# Run React frontend unit tests with coverage report
.PHONY: test-frontend-coverage
test-frontend-coverage:
	cd $(FRONTEND_DIR) && npm run test:coverage

# Run all tests
.PHONY: test
test: test-go test-frontend

# Run end-to-end tests
.PHONY: test-e2e
test-e2e:
	cd e2e && npm install && npm run test

# Seed the database (requires the server to run with --enable-seed-endpoint,
# which the run-backend targets above pass; #2039).
.PHONY: seed-db
seed-db:
	@echo "Seeding the database..."
	curl -X POST http://localhost:3333/api/v1/seed

# Lint Go code
.PHONY: lint-go
lint-go:
	@echo "Running nolintguard..."
	cd $(BACKEND_DIR) && go tool nolintguard ./...
	@echo ""
	@echo "Running qtlint..."
	cd $(BACKEND_DIR) && go tool qtlint ./...
	@echo ""
	@echo "Running golangci-lint..."
	cd $(BACKEND_DIR) && golangci-lint run

# Lint Go code with auto-fix
.PHONY: lint-go-fix
lint-go-fix:
	@echo "Running go fix..."
	cd $(BACKEND_DIR) && go fix ./...
	@echo "Running qtlint with auto-fix..."
	cd $(BACKEND_DIR) && go tool qtlint -fix ./...
	@echo ""
	@echo "Running golangci-lint with auto-fix..."
	cd $(BACKEND_DIR) && golangci-lint run --fix

# Lint the React frontend (ESLint flat config)
.PHONY: lint-frontend
lint-frontend:
	cd $(FRONTEND_DIR) && npm run lint

# Typecheck the React frontend
.PHONY: typecheck-frontend
typecheck-frontend:
	cd $(FRONTEND_DIR) && npm run typecheck

# Regenerate the OpenAPI/Swagger spec AND the matching React TypeScript
# types in one go. Output: go/docs/swagger.{yaml,json,go} and
# frontend/src/types/api.d.ts. Both halves are guarded in CI:
# `Swagger Docs Sync` fails on a stale go/docs and `Frontend Codegen Drift`
# fails on a stale frontend/src/types/api.d.ts. Bundling them avoids the
# class of "regen swagger, forget the FE codegen" mistakes — any change to
# the swagger annotations now produces both artifacts in one command.
# See devdocs/backend/openapi.md.
.PHONY: swagger
swagger: swagger-backend codegen-frontend

# Regenerate ONLY the Go OpenAPI spec, no FE codegen. Useful when you
# want to inspect spec drift without touching frontend artifacts.
.PHONY: swagger-backend
swagger-backend:
	cd $(BACKEND_DIR) && $(GO_CMD) tool swag init --output docs

# Re-render go/schema/schema.hcl from the //ptah:schema:* annotations. The
# annotations stay the source of truth; this is a derived artifact, and
# `Schema Artifact Sync` in CI fails on a stale one. See #2420.
.PHONY: schema-hcl
schema-hcl:
	./scripts/generate-schema-hcl.sh

# Regenerate the React frontend's TypeScript types from go/docs/swagger.json.
# Normally invoked transitively via `make swagger`; kept as its own target
# so dev workflows can regen FE-only after a manual swagger.json edit.
.PHONY: codegen-frontend
codegen-frontend:
	cd $(FRONTEND_DIR) && npm run codegen

.PHONY: codegen-frontend-check
codegen-frontend-check:
	cd $(FRONTEND_DIR) && npm run codegen:check

# Check that all Go entity schema changes have a corresponding migration.
# Requires POSTGRES_TEST_DSN to point to a PostgreSQL instance that has all migrations applied.
.PHONY: lint-migrations
lint-migrations: build-inventool
	@if [ -z "$(POSTGRES_TEST_DSN)" ]; then \
		echo "❌ POSTGRES_TEST_DSN is not set — cannot run migration lint. Please set POSTGRES_TEST_DSN to a PostgreSQL test database DSN."; \
		exit 1; \
	fi
	@echo "Applying all migrations..."
	$(INVENTOOL_PATH) db migrations up --db-dsn "$(POSTGRES_TEST_DSN)"
	@echo ""
	@echo "Checking for pending schema changes..."
	$(INVENTOOL_PATH) db migrations generate --check --db-dsn "$(POSTGRES_TEST_DSN)"

# Run all linters
.PHONY: lint
lint: lint-go lint-frontend

# Clean build artifacts
.PHONY: clean
clean:
	rm -rf $(BIN_DIR)
	cd $(FRONTEND_DIR) && npm run clean

# Install dependencies
.PHONY: deps
deps:
	cd $(BACKEND_DIR) && $(GO_CMD) mod download && $(GO_CMD) mod tidy
	cd $(FRONTEND_DIR) && npm install

# Production Docker operations
.PHONY: docker-build
docker-build:
	docker build --target production -t inventario:latest .

.PHONY: docker-up
docker-up:
	docker-compose --profile production up -d

.PHONY: docker-down
docker-down:
	docker-compose --profile production down

.PHONY: docker-logs
docker-logs:
	docker-compose --profile production logs -f

.PHONY: docker-clean
docker-clean:
	docker-compose --profile production down -v
	docker system prune -f

# Development Docker operations
.PHONY: docker-dev-up
docker-dev-up:
	docker-compose --profile dev up -d

.PHONY: docker-dev-down
docker-dev-down:
	docker-compose --profile dev down

.PHONY: docker-dev-logs
docker-dev-logs:
	docker-compose --profile dev logs -f

# Test Docker operations
.PHONY: docker-test-build
docker-test-build:
	docker build --target test-runner -t inventario:test .

.PHONY: docker-test-up
docker-test-up:
	docker-compose --profile test up -d postgres-test

.PHONY: docker-test-down
docker-test-down:
	docker-compose --profile test down

.PHONY: docker-test-clean
docker-test-clean:
	docker-compose --profile test down -v
	docker rmi inventario:test 2>/dev/null || true

.PHONY: docker-test-migrate
docker-test-migrate:
	@echo "Running database migrations in Docker..."
	docker-compose --profile test run --rm inventario-test-migrate

.PHONY: docker-test-go
docker-test-go:
	@echo "Running Go tests in Docker..."
	docker-compose --profile test run --rm inventario-test

.PHONY: docker-test-go-postgres
docker-test-go-postgres:
	@echo "Running PostgreSQL tests in Docker..."
	docker-compose --profile test run --rm inventario-test-postgres

.PHONY: docker-test-logs
docker-test-logs:
	docker-compose --profile test logs -f

# Generate help
.PHONY: help
help:
	@echo "Available commands:"
	@echo "  all                     - Build everything (default)"
	@echo "  build                   - Build backend and frontend"
	@echo "  build-backend           - Build backend with embedded frontend"
	@echo "  build-backend-nofe      - Build backend without frontend"
	@echo "  build-frontend          - Build only the frontend"
	@echo "  build-inventool         - Build the inventool CLI"
	@echo "  version                 - Show version information that will be injected"
	@echo "  run-backend             - Run the backend server"
	@echo "  run-backend-postgres    - Run the backend server with PostgreSQL"
	@echo "  run-frontend            - Run the frontend dev server"
	@echo "  run-dev                 - Run both servers concurrently (for development)"
	@echo "  test                    - Run all tests"
	@echo "  test-go                 - Run Go tests (excluding PostgreSQL)"
	@echo "  test-go-postgres        - Run PostgreSQL registry tests"
	@echo "  test-go-all             - Run all Go tests including PostgreSQL"
	@echo "  test-frontend           - Run frontend tests"
	@echo "  test-frontend-coverage  - Run frontend tests with coverage report"
	@echo "  test-e2e                - Run end-to-end tests"
	@echo "  seed-db                 - Seed the database with test data"
	@echo "  lint                    - Run all linters"
	@echo "  lint-go                 - Lint Go code"
	@echo "  lint-go-fix             - Lint Go code with auto-fix"
	@echo "  lint-frontend           - Lint frontend code"
	@echo "  typecheck-frontend      - Typecheck the React frontend"
	@echo "  swagger                 - Regenerate OpenAPI spec and frontend types"
	@echo "  swagger-backend         - Regenerate only the Go OpenAPI spec"
	@echo "  codegen-frontend        - Regenerate frontend types from swagger.json"
	@echo "  codegen-frontend-check  - Check frontend types are up to date"
	@echo "  lint-migrations         - Check for missing migrations vs schema annotations"
	@echo "  install-hooks           - Install local git hooks"
	@echo "  clean                   - Clean build artifacts"
	@echo "  deps                    - Install dependencies"
	@echo "  docker-build            - Build Docker image for production"
	@echo "  docker-up               - Start Docker services (production)"
	@echo "  docker-down             - Stop Docker services (production)"
	@echo "  docker-logs             - View Docker logs (production)"
	@echo "  docker-clean            - Clean Docker containers and volumes (production)"
	@echo "  docker-dev-up           - Start Docker services (development)"
	@echo "  docker-dev-down         - Stop Docker services (development)"
	@echo "  docker-dev-logs         - View Docker logs (development)"
	@echo "  docker-test-build       - Build Docker test image"
	@echo "  docker-test-up          - Start Docker test database"
	@echo "  docker-test-down        - Stop Docker test services"
	@echo "  docker-test-clean       - Clean Docker test containers and volumes"
	@echo "  docker-test-migrate     - Run database migrations in Docker"
	@echo "  docker-test-go          - Run Go tests in Docker"
	@echo "  docker-test-go-postgres - Run PostgreSQL tests in Docker"
	@echo "  docker-test-logs        - View Docker test logs"
