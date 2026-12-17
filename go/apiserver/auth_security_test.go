package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"
	"github.com/golang-jwt/jwt/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// mockUserRegistryForSecurityTests implements registry.UserRegistry for security testing
type mockUserRegistryForSecurityTests struct {
	users map[string]*models.User
}

func (m *mockUserRegistryForSecurityTests) Get(ctx context.Context, id string) (*models.User, error) {
	if user, exists := m.users[id]; exists {
		return user, nil
	}
	return nil, registry.ErrNotFound
}

func (m *mockUserRegistryForSecurityTests) GetByEmail(ctx context.Context, tenantID, email string) (*models.User, error) {
	for _, user := range m.users {
		if user.Email == email {
			return user, nil
		}
	}
	return nil, registry.ErrNotFound
}

func (m *mockUserRegistryForSecurityTests) Update(ctx context.Context, user models.User) (*models.User, error) {
	m.users[user.ID] = &user
	return &user, nil
}

func (m *mockUserRegistryForSecurityTests) Create(ctx context.Context, user models.User) (*models.User, error) {
	m.users[user.ID] = &user
	return &user, nil
}

func (m *mockUserRegistryForSecurityTests) Delete(ctx context.Context, id string) error {
	delete(m.users, id)
	return nil
}

func (m *mockUserRegistryForSecurityTests) List(ctx context.Context) ([]*models.User, error) {
	var users []*models.User
	for _, user := range m.users {
		users = append(users, user)
	}
	return users, nil
}

func (m *mockUserRegistryForSecurityTests) Count(ctx context.Context) (int, error) {
	return len(m.users), nil
}

func (m *mockUserRegistryForSecurityTests) ListByTenant(ctx context.Context, tenantID string) ([]*models.User, error) {
	var users []*models.User
	for _, user := range m.users {
		if user.TenantID == tenantID {
			users = append(users, user)
		}
	}
	return users, nil
}

func (m *mockUserRegistryForSecurityTests) ListAdminByTenant(ctx context.Context, tenantID string, opts registry.AdminUserListOptions) ([]*registry.AdminUserListItem, int, error) {
	return nil, 0, nil
}

func (m *mockUserRegistryForSecurityTests) CountSessionsByUser(ctx context.Context, userID string) (int, error) {
	return 0, nil
}

func (m *mockUserRegistryForSecurityTests) UpdateFields(_ context.Context, user models.User, fields ...registry.UserField) (*models.User, error) {
	if err := registry.CheckUserFieldsUpdate(user, fields); err != nil {
		return nil, err
	}
	stored, exists := m.users[user.ID]
	if !exists {
		return nil, registry.ErrNotFound
	}
	updated := *stored
	registry.ApplyUserFields(&updated, user, fields)
	m.users[user.ID] = &updated
	return new(updated), nil
}

func (m *mockUserRegistryForSecurityTests) ActivatePendingEmailVerification(context.Context, string, string) (bool, error) {
	return false, nil
}

func TestAuthSecurity_LoginBruteForceProtection(t *testing.T) {
	jwtSecret := []byte("test-secret-32-bytes-minimum-length")

	// Create test user
	testUser := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "user-123"},
			TenantID: "test-tenant-id",
		},
		Email:    "test@example.com",
		Name:     "Test User",
		IsActive: true,
	}
	testUser.SetPassword("ValidPassword123")

	userRegistry := &mockUserRegistryForSecurityTests{
		users: map[string]*models.User{
			"user-123": testUser,
		},
	}

	limiter := services.NewInMemoryAuthRateLimiter()

	// Create auth handler
	authHandler := apiserver.Auth(apiserver.AuthParams{UserRegistry: userRegistry, RateLimiter: limiter, JWTSecret: jwtSecret})

	// Inject tenant context so the login handler can resolve the tenant from context
	// (normally done by PublicTenantMiddleware in the full APIServer stack).
	testTenant := &models.Tenant{
		EntityID: models.EntityID{ID: "test-tenant-id"},
		Status:   models.TenantStatusActive,
	}
	r := chi.NewRouter()
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			ctx := apiserver.WithTenant(r.Context(), testTenant)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	})
	r.Route("/auth", authHandler)

	tests := []struct {
		name           string
		email          string
		password       string
		expectedStatus int
		description    string
	}{
		{
			name:           "valid credentials",
			email:          "test@example.com",
			password:       "ValidPassword123",
			expectedStatus: http.StatusOK,
			description:    "Should allow valid login",
		},
		{
			name:           "invalid password attempt 1",
			email:          "test@example.com",
			password:       "wrongpassword",
			expectedStatus: http.StatusUnauthorized,
			description:    "Should reject invalid password",
		},
		{
			name:           "invalid password attempt 2",
			email:          "test@example.com",
			password:       "anotherwrongpassword",
			expectedStatus: http.StatusUnauthorized,
			description:    "Should reject multiple invalid passwords",
		},
		{
			name:           "sql injection attempt",
			email:          "test@example.com' OR '1'='1",
			password:       "password",
			expectedStatus: http.StatusUnauthorized,
			description:    "Should reject SQL injection attempts",
		},
		{
			name:           "xss attempt in email",
			email:          "<script>alert('xss')</script>@example.com",
			password:       "password",
			expectedStatus: http.StatusUnauthorized,
			description:    "Should handle XSS attempts safely",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			loginReq := map[string]string{
				"email":    tt.email,
				"password": tt.password,
			}
			reqBody, _ := json.Marshal(loginReq)

			req := httptest.NewRequest("POST", "/auth/login", bytes.NewBuffer(reqBody))
			req.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()

			r.ServeHTTP(w, req)

			c.Assert(w.Code, qt.Equals, tt.expectedStatus, qt.Commentf(tt.description))

			// For unauthorized attempts, ensure no sensitive information is leaked
			if tt.expectedStatus == http.StatusUnauthorized {
				body := w.Body.String()
				c.Assert(body, qt.Contains, "Invalid credentials",
					qt.Commentf("Should use generic error message"))
				c.Assert(body, qt.Not(qt.Contains), "user not found",
					qt.Commentf("Should not reveal user existence"))
				c.Assert(body, qt.Not(qt.Contains), "password",
					qt.Commentf("Should not mention password in error"))
			}
		})
	}
}

func TestAuthSecurity_LoginRateLimitHeadersAndBlocking(t *testing.T) {
	c := qt.New(t)

	jwtSecret := []byte("test-secret-32-bytes-minimum-length")

	// Create test user
	testUser := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "user-rl"},
			TenantID: "test-tenant-id",
		},
		Email:    "ratelimit@example.com",
		Name:     "Rate Limit User",
		IsActive: true,
	}
	testUser.SetPassword("ValidPassword123")

	userRegistry := &mockUserRegistryForSecurityTests{users: map[string]*models.User{"user-rl": testUser}}
	limiter := services.NewInMemoryAuthRateLimiter()

	authHandler := apiserver.Auth(apiserver.AuthParams{UserRegistry: userRegistry, RateLimiter: limiter, JWTSecret: jwtSecret})
	rateLimitTenant := &models.Tenant{EntityID: models.EntityID{ID: "test-tenant-id"}, Status: models.TenantStatusActive}
	r := chi.NewRouter()
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			ctx := apiserver.WithTenant(r.Context(), rateLimitTenant)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	})
	r.Route("/auth", authHandler)

	makeReq := func(ip string) *httptest.ResponseRecorder {
		loginReq := map[string]string{"email": testUser.Email, "password": "ValidPassword123"}
		reqBody, _ := json.Marshal(loginReq)
		req := httptest.NewRequest("POST", "/auth/login", bytes.NewBuffer(reqBody))
		req.Header.Set("Content-Type", "application/json")
		req.RemoteAddr = ip + ":1234"
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		return w
	}

	// First 5 should succeed.
	for range 5 {
		w := makeReq("10.0.0.1")
		c.Assert(w.Code, qt.Equals, http.StatusOK)
		c.Assert(w.Header().Get("X-RateLimit-Limit"), qt.Equals, "5")
		c.Assert(w.Header().Get("X-RateLimit-Remaining"), qt.Not(qt.Equals), "")
		c.Assert(w.Header().Get("X-RateLimit-Reset"), qt.Not(qt.Equals), "")
	}

	// 6th should be blocked.
	w := makeReq("10.0.0.1")
	c.Assert(w.Code, qt.Equals, http.StatusTooManyRequests)
	c.Assert(w.Header().Get("X-RateLimit-Limit"), qt.Equals, "5")
	c.Assert(w.Header().Get("X-RateLimit-Remaining"), qt.Equals, "0")
	c.Assert(w.Header().Get("Retry-After"), qt.Not(qt.Equals), "")
}

func TestAuthSecurity_AccountLockoutAfterFailedLogins(t *testing.T) {
	jwtSecret := []byte("test-secret-32-bytes-minimum-length")

	// Create test user
	testUser := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "user-lockout"},
			TenantID: "test-tenant-id",
		},
		Email:    "lockout@example.com",
		Name:     "Lockout User",
		IsActive: true,
	}
	testUser.SetPassword("ValidPassword123")

	userRegistry := &mockUserRegistryForSecurityTests{users: map[string]*models.User{"user-lockout": testUser}}
	limiter := services.NewInMemoryAuthRateLimiter()

	authHandler := apiserver.Auth(apiserver.AuthParams{UserRegistry: userRegistry, RateLimiter: limiter, JWTSecret: jwtSecret})
	lockoutTenant := &models.Tenant{EntityID: models.EntityID{ID: "test-tenant-id"}, Status: models.TenantStatusActive}
	r := chi.NewRouter()
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			ctx := apiserver.WithTenant(r.Context(), lockoutTenant)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	})
	r.Route("/auth", authHandler)

	makeReq := func(ip string) *httptest.ResponseRecorder {
		loginReq := map[string]string{"email": testUser.Email, "password": "wrongpassword"}
		reqBody, _ := json.Marshal(loginReq)
		req := httptest.NewRequest("POST", "/auth/login", bytes.NewBuffer(reqBody))
		req.Header.Set("Content-Type", "application/json")
		req.RemoteAddr = ip + ":1234"
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		return w
	}

	// 5 failed attempts from different IPs should still lead to lockout.
	for i := range 5 {
		w := makeReq("10.0.0." + strconv.Itoa(i+1))
		qt.New(t).Assert(w.Code, qt.Equals, http.StatusUnauthorized)
	}

	// Next attempt from a new IP should be locked out (not IP rate limited).
	w := makeReq("10.0.0.200")
	c := qt.New(t)
	c.Assert(w.Code, qt.Equals, http.StatusTooManyRequests)
	c.Assert(w.Header().Get("Retry-After"), qt.Not(qt.Equals), "")
}

func TestAuthSecurity_JWTTokenSecurity(t *testing.T) {
	jwtSecret := []byte("test-secret-32-bytes-minimum-length")
	weakSecret := []byte("weak")

	tests := []struct {
		name        string
		tokenClaims jwt.MapClaims
		secret      []byte
		expectValid bool
		description string
	}{
		{
			name: "valid token",
			tokenClaims: jwt.MapClaims{
				"user_id":    "user-123",
				"role":       "user",
				"token_type": "access",
				"exp":        time.Now().Add(time.Hour).Unix(),
			},
			secret:      jwtSecret,
			expectValid: true,
			description: "Should accept valid token",
		},
		{
			name: "expired token",
			tokenClaims: jwt.MapClaims{
				"user_id": "user-123",
				"role":    "user",
				"exp":     time.Now().Add(-time.Hour).Unix(),
			},
			secret:      jwtSecret,
			expectValid: false,
			description: "Should reject expired token",
		},
		{
			name: "token with wrong secret",
			tokenClaims: jwt.MapClaims{
				"user_id": "user-123",
				"role":    "user",
				"exp":     time.Now().Add(time.Hour).Unix(),
			},
			secret:      weakSecret,
			expectValid: false,
			description: "Should reject token signed with wrong secret",
		},
		{
			name: "token without user_id",
			tokenClaims: jwt.MapClaims{
				"role": "user",
				"exp":  time.Now().Add(time.Hour).Unix(),
			},
			secret:      jwtSecret,
			expectValid: false,
			description: "Should reject token without user_id",
		},
		{
			name: "token without expiration",
			tokenClaims: jwt.MapClaims{
				"user_id": "user-123",
				"role":    "user",
			},
			secret:      jwtSecret,
			expectValid: false,
			description: "Should reject token without expiration",
		},
	}

	// Create test user
	testUser := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "user-123"},
			TenantID: "test-tenant-id",
		},
		Email:    "test@example.com",
		Name:     "Test User",
		IsActive: true,
	}

	userRegistry := &mockUserRegistryForSecurityTests{
		users: map[string]*models.User{
			"user-123": testUser,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Create token with test claims
			token := jwt.NewWithClaims(jwt.SigningMethodHS256, tt.tokenClaims)
			tokenString, err := token.SignedString(tt.secret)
			c.Assert(err, qt.IsNil)

			// Create middleware
			middleware := apiserver.JWTMiddleware(jwtSecret, userRegistry, nil)

			// Create test handler
			handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(http.StatusOK)
			})

			// Test the middleware
			req := httptest.NewRequest("GET", "/test", nil)
			req.Header.Set("Authorization", "Bearer "+tokenString)
			w := httptest.NewRecorder()

			middleware(handler).ServeHTTP(w, req)

			if tt.expectValid {
				c.Assert(w.Code, qt.Equals, http.StatusOK, qt.Commentf(tt.description))
			} else {
				c.Assert(w.Code, qt.Not(qt.Equals), http.StatusOK, qt.Commentf(tt.description))
			}
		})
	}
}

func TestAuthSecurity_UserStatusValidation(t *testing.T) {
	jwtSecret := []byte("test-secret-32-bytes-minimum-length")

	// Create active and inactive users
	activeUser := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "active-user"},
			TenantID: "test-tenant-id",
		},
		Email:    "active@example.com",
		Name:     "Active User",
		IsActive: true,
	}

	inactiveUser := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "inactive-user"},
			TenantID: "test-tenant-id",
		},
		Email:    "inactive@example.com",
		Name:     "Inactive User",
		IsActive: false,
	}

	userRegistry := &mockUserRegistryForSecurityTests{
		users: map[string]*models.User{
			"active-user":   activeUser,
			"inactive-user": inactiveUser,
		},
	}

	tests := []struct {
		name           string
		userID         string
		expectedStatus int
		description    string
	}{
		{
			name:           "active user access",
			userID:         "active-user",
			expectedStatus: http.StatusOK,
			description:    "Should allow access for active user",
		},
		{
			name:           "inactive user access",
			userID:         "inactive-user",
			expectedStatus: http.StatusForbidden,
			description:    "Should deny access for inactive user",
		},
		{
			name:           "non-existent user",
			userID:         "non-existent",
			expectedStatus: http.StatusUnauthorized,
			description:    "Should deny access for non-existent user",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Create valid token for the user
			token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
				"user_id":    tt.userID,
				"role":       "user",
				"token_type": "access",
				"exp":        time.Now().Add(time.Hour).Unix(),
			})
			tokenString, err := token.SignedString(jwtSecret)
			c.Assert(err, qt.IsNil)

			// Create middleware
			middleware := apiserver.JWTMiddleware(jwtSecret, userRegistry, nil)

			// Create test handler
			handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(http.StatusOK)
			})

			// Test the middleware
			req := httptest.NewRequest("GET", "/test", nil)
			req.Header.Set("Authorization", "Bearer "+tokenString)
			w := httptest.NewRecorder()

			middleware(handler).ServeHTTP(w, req)

			c.Assert(w.Code, qt.Equals, tt.expectedStatus, qt.Commentf(tt.description))
		})
	}
}

func TestAuthSecurity_MaliciousTokens(t *testing.T) {
	jwtSecret := []byte("test-secret-32-bytes-minimum-length")

	userRegistry := &mockUserRegistryForSecurityTests{
		users: map[string]*models.User{},
	}

	tests := []struct {
		name        string
		token       string
		description string
	}{
		{
			name:        "malformed token",
			token:       "not.a.valid.jwt.token",
			description: "Should reject malformed tokens",
		},
		{
			name:        "empty token",
			token:       "",
			description: "Should reject empty tokens",
		},
		{
			name:        "token with null bytes",
			token:       "eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJ1c2VyX2lkIjoidXNlci0xMjMiLCJyb2xlIjoidXNlciIsImV4cCI6MTY5OTk5OTk5OX0\x00.signature",
			description: "Should reject tokens with null bytes",
		},
		{
			name:        "extremely long token",
			token:       strings.Repeat("a", 10000),
			description: "Should handle extremely long tokens gracefully",
		},
		{
			name:        "token with unicode characters",
			token:       "eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJ1c2VyX2lkIjoi🚀💻🔐",
			description: "Should handle unicode characters safely",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			// Create middleware
			middleware := apiserver.JWTMiddleware(jwtSecret, userRegistry, nil)

			// Create test handler
			handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(http.StatusOK)
			})

			// Test the middleware
			req := httptest.NewRequest("GET", "/test", nil)
			req.Header.Set("Authorization", "Bearer "+tt.token)
			w := httptest.NewRecorder()

			middleware(handler).ServeHTTP(w, req)

			// All malicious tokens should be rejected
			c.Assert(w.Code, qt.Not(qt.Equals), http.StatusOK, qt.Commentf(tt.description))
		})
	}
}
