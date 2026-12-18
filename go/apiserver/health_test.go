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
)

type healthResponse struct {
	Status string `json:"status"`
}

type readinessCheckResponse struct {
	Status  string `json:"status"`
	Latency string `json:"latency"`
	Error   string `json:"error"`
}

type readinessResponse struct {
	Status    string                            `json:"status"`
	Timestamp string                            `json:"timestamp"`
	Checks    map[string]readinessCheckResponse `json:"checks"`
}

type failingRedisPinger struct {
	err error
}

func (p *failingRedisPinger) Ping(_ context.Context) error {
	return p.err
}

func TestHealthz(t *testing.T) {
	c := qt.New(t)

	params, _, _ := newParams()
	handler := apiserver.APIServer(params, &mockRestoreWorker{})

	req := httptest.NewRequest(http.MethodGet, "/healthz", nil)
	rr := httptest.NewRecorder()
	handler.ServeHTTP(rr, req)

	c.Assert(rr.Code, qt.Equals, http.StatusOK)

	var body healthResponse
	err := json.Unmarshal(rr.Body.Bytes(), &body)
	c.Assert(err, qt.IsNil)
	c.Assert(body.Status, qt.Equals, "alive")
}

func TestReadyz_DBAndRedisSkipped(t *testing.T) {
	c := qt.New(t)

	params, _, _ := newParams()
	handler := apiserver.APIServer(params, &mockRestoreWorker{})

	req := httptest.NewRequest(http.MethodGet, "/readyz", nil)
	rr := httptest.NewRecorder()
	handler.ServeHTTP(rr, req)

	c.Assert(rr.Code, qt.Equals, http.StatusOK)

	var body readinessResponse
	err := json.Unmarshal(rr.Body.Bytes(), &body)
	c.Assert(err, qt.IsNil)
	c.Assert(body.Status, qt.Equals, "ready")
	c.Assert(body.Timestamp, qt.Not(qt.Equals), "")
	c.Assert(body.Checks["database"].Status, qt.Equals, "ok")
	c.Assert(body.Checks["redis"].Status, qt.Equals, "skipped")
}

func TestReadyz_DBFailure(t *testing.T) {
	c := qt.New(t)

	params, _, _ := newParams()
	params.FactorySet.PingFn = func(_ context.Context) error {
		return errors.New("database unavailable")
	}
	handler := apiserver.APIServer(params, &mockRestoreWorker{})

	req := httptest.NewRequest(http.MethodGet, "/readyz", nil)
	rr := httptest.NewRecorder()
	handler.ServeHTTP(rr, req)

	c.Assert(rr.Code, qt.Equals, http.StatusServiceUnavailable)

	var body readinessResponse
	err := json.Unmarshal(rr.Body.Bytes(), &body)
	c.Assert(err, qt.IsNil)
	c.Assert(body.Status, qt.Equals, "not_ready")
	c.Assert(body.Checks["database"].Status, qt.Equals, "error")
	c.Assert(body.Checks["database"].Error, qt.Equals, "dependency unavailable")
	c.Assert(body.Checks["database"].Error, qt.Not(qt.Contains), "database unavailable")
}

func TestReadyz_RedisFailureWhenConfigured(t *testing.T) {
	c := qt.New(t)

	params, _, _ := newParams()
	params.RedisPinger = &failingRedisPinger{err: errors.New("redis unavailable")}
	handler := apiserver.APIServer(params, &mockRestoreWorker{})

	req := httptest.NewRequest(http.MethodGet, "/readyz", nil)
	rr := httptest.NewRecorder()
	handler.ServeHTTP(rr, req)

	c.Assert(rr.Code, qt.Equals, http.StatusServiceUnavailable)

	var body readinessResponse
	err := json.Unmarshal(rr.Body.Bytes(), &body)
	c.Assert(err, qt.IsNil)
	c.Assert(body.Status, qt.Equals, "not_ready")
	c.Assert(body.Checks["database"].Status, qt.Equals, "ok")
	c.Assert(body.Checks["redis"].Status, qt.Equals, "error")
	c.Assert(body.Checks["redis"].Error, qt.Equals, "dependency unavailable")
	c.Assert(body.Checks["redis"].Error, qt.Not(qt.Contains), "redis unavailable")
}

// Uptime monitors often probe with HEAD (#2150). HEAD must reach the health
// handlers rather than the SPA catch-all, which answers 200 for any path.
func TestHealthChecks_Head(t *testing.T) {
	cases := []struct {
		name     string
		path     string
		dbDown   bool
		wantCode int
	}{
		{name: "healthz", path: "/healthz", wantCode: http.StatusOK},
		{name: "readyz when ready", path: "/readyz", wantCode: http.StatusOK},
		{name: "readyz when the database is down", path: "/readyz", dbDown: true, wantCode: http.StatusServiceUnavailable},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			params, _, _ := newParams()
			if tc.dbDown {
				params.FactorySet.PingFn = func(_ context.Context) error {
					return errors.New("database unavailable")
				}
			}
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			req := httptest.NewRequest(http.MethodHead, tc.path, nil)
			rr := httptest.NewRecorder()
			handler.ServeHTTP(rr, req)

			c.Assert(rr.Code, qt.Equals, tc.wantCode)
			c.Assert(rr.Header().Get("Content-Type"), qt.Equals, "application/json")
		})
	}
}
