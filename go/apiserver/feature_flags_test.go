package apiserver_test

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// Public, unauthenticated feature-flags endpoint (#1616). The FE reads
// these at boot to hide entry points for features whose backend is
// gated off. Stable JSON keys; flipping a flag at server boot must
// flip the corresponding field in the response and no other field.

func TestFeatureFlags(t *testing.T) {
	cases := []struct {
		name                string
		featureFlag         bool
		withAuth            bool
		wantCurrencyEnabled bool
	}{
		{
			name:                "currency_migration enabled returns the flag set to true",
			featureFlag:         true,
			withAuth:            true,
			wantCurrencyEnabled: true,
		},
		{
			name:                "currency_migration disabled returns the flag set to false",
			featureFlag:         false,
			withAuth:            true,
			wantCurrencyEnabled: false,
		},
		{
			// The endpoint is public — anonymous callers must get the
			// flags too, since the FE needs them on the login surface
			// to hide CTAs for gated-off features.
			name:                "no auth required",
			featureFlag:         true,
			withAuth:            false,
			wantCurrencyEnabled: true,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			params, _, _ := newParams()
			params.FeatureCurrencyMigration = tc.featureFlag
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			req := httptest.NewRequest(http.MethodGet, "/api/v1/feature-flags", nil)
			// The withAuth flag is a placeholder for future flags that
			// might be tenant-scoped; today the surface is unconditionally
			// public, so no header is set in either branch.
			_ = tc.withAuth
			rr := httptest.NewRecorder()
			handler.ServeHTTP(rr, req)

			c.Assert(rr.Code, qt.Equals, http.StatusOK)
			c.Assert(rr.Header().Get("Content-Type"), qt.Equals, "application/json")

			var flags apiserver.FeatureFlags
			c.Assert(json.Unmarshal(rr.Body.Bytes(), &flags), qt.IsNil)
			c.Assert(flags.CurrencyMigration, qt.Equals, tc.wantCurrencyEnabled)
		})
	}
}

// The plans flag (#1389) is off unless the deployment turns it on, and it
// moves on its own: the other flags keep their values either way.
func TestFeatureFlags_Plans(t *testing.T) {
	cases := []struct {
		name      string
		enabled   bool
		wantPlans bool
	}{
		{name: "plans off by default", enabled: false, wantPlans: false},
		{name: "plans on when the deployment enables them", enabled: true, wantPlans: true},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			params, _, _ := newParams()
			params.PlansEnabled = tc.enabled
			params.FeatureCurrencyMigration = true
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			req := httptest.NewRequest(http.MethodGet, "/api/v1/feature-flags", nil)
			rr := httptest.NewRecorder()
			handler.ServeHTTP(rr, req)

			c.Assert(rr.Code, qt.Equals, http.StatusOK)

			var raw map[string]any
			c.Assert(json.Unmarshal(rr.Body.Bytes(), &raw), qt.IsNil)
			c.Assert(raw["plans"], qt.Equals, tc.wantPlans)
			c.Assert(raw["currency_migration"], qt.IsTrue)
		})
	}
}

// The status page link (#2150) reaches anonymous callers when the operator
// set one, and the key is left out entirely when not, so the sign-in screens
// show no link.
func TestFeatureFlags_StatusPageURL(t *testing.T) {
	cases := []struct {
		name          string
		statusPageURL string
		wantPresent   bool
	}{
		{name: "unset leaves the key out", statusPageURL: "", wantPresent: false},
		{name: "set is returned as is", statusPageURL: "https://status.example.com/inventario", wantPresent: true},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			params, _, _ := newParams()
			params.StatusPageURL = tc.statusPageURL
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			req := httptest.NewRequest(http.MethodGet, "/api/v1/feature-flags", nil)
			rr := httptest.NewRecorder()
			handler.ServeHTTP(rr, req)

			c.Assert(rr.Code, qt.Equals, http.StatusOK)

			var raw map[string]any
			c.Assert(json.Unmarshal(rr.Body.Bytes(), &raw), qt.IsNil)
			got, present := raw["status_page_url"]
			c.Assert(present, qt.Equals, tc.wantPresent)
			if tc.wantPresent {
				c.Assert(got, qt.Equals, tc.statusPageURL)
			}
		})
	}
}

// unreachableTenants fails every tenant lookup, as the tenant registry does
// when the database is down.
type unreachableTenants struct{ registry.TenantRegistry }

var errTenantsUnreachable = errors.New("connection refused")

func (unreachableTenants) GetByDomain(context.Context, string) (*models.Tenant, error) {
	return nil, errTenantsUnreachable
}

func (unreachableTenants) GetDefault(context.Context) (*models.Tenant, error) {
	return nil, errTenantsUnreachable
}

func (unreachableTenants) GetBySlug(context.Context, string) (*models.Tenant, error) {
	return nil, errTenantsUnreachable
}

// The status page link is for outages (#2150), so the flags must still be
// served when the tenant lookup fails because the database is down.
func TestFeatureFlags_ServedWhenTenantLookupFails(t *testing.T) {
	c := qt.New(t)
	params, _, _ := newParams()
	params.StatusPageURL = "https://status.example.com"
	params.FactorySet.TenantRegistry = unreachableTenants{params.FactorySet.TenantRegistry}
	handler := apiserver.APIServer(params, &mockRestoreWorker{})

	// Another public /api/v1 route still needs the tenant, so the failing
	// registry is in effect.
	other := httptest.NewRecorder()
	handler.ServeHTTP(other, httptest.NewRequest(http.MethodGet, "/api/v1/currencies", nil))
	c.Assert(other.Code, qt.Not(qt.Equals), http.StatusOK)

	rr := httptest.NewRecorder()
	handler.ServeHTTP(rr, httptest.NewRequest(http.MethodGet, "/api/v1/feature-flags", nil))
	c.Assert(rr.Code, qt.Equals, http.StatusOK)

	var flags apiserver.FeatureFlags
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &flags), qt.IsNil)
	c.Assert(flags.StatusPageURL, qt.Equals, "https://status.example.com")
}
