package store

import (
	"errors"

	"github.com/go-extras/errx"

	"go.5x5.cz/inventario/registry"
)

var (
	ErrNotFound                = registry.ErrNotFound
	ErrUserIDRequired          = errors.New("user ID is required")
	ErrGroupIDRequired         = errors.New("group ID is required")
	ErrTenantIDRequired        = errors.New("tenant ID is required")
	ErrCreatedByUserIDRequired = errors.New("created_by_user_id is required")

	// ErrInvalidSessionValue is returned for a tenant, user or group ID that
	// contains a backslash or a NUL byte. Such a value never reaches
	// PostgreSQL, and no transaction begins; see quoteSessionValue.
	ErrInvalidSessionValue = errx.NewSentinel("session context value contains a backslash or a NUL byte")
)
