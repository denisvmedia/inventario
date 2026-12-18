package bootstrap

// White-box: buildServerParams is unexported, and the upload limit and the
// status page URL it hands the API server are only visible in the
// apiserver.Params it returns.

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/registry/memory"
)

// TestBuildServerParams_ZeroUploadLimitMeansDefault pins that the API server
// gets the default upload limit when --max-upload-bytes=0 leaves the setting
// at 0 after SetDefaults.
func TestBuildServerParams_ZeroUploadLimitMeansDefault(t *testing.T) {
	c := qt.New(t)
	cfg := Config{UploadLocation: "file://" + c.TempDir() + "?create_dir=1"}
	cfg.SetDefaults()
	cfg.MaxUploadBytes = 0

	setup, err := buildServerParams(&cfg, memory.NewFactorySet(), "memory://")
	c.Assert(err, qt.IsNil)
	c.Cleanup(setup.closeReadinessRedisPinger)

	c.Assert(setup.params.MaxUploadBytes, qt.Equals, int64(1<<30))
}

// TestBuildServerParams_StatusPageURL pins that a valid --status-page-url
// reaches the API server trimmed and that an invalid one stops the server
// before it starts (#2150).
func TestBuildServerParams_StatusPageURL(t *testing.T) {
	c := qt.New(t)

	cfg := Config{UploadLocation: "file://" + c.TempDir() + "?create_dir=1"}
	cfg.SetDefaults()
	cfg.StatusPageURL = " https://status.example.com "
	setup, err := buildServerParams(&cfg, memory.NewFactorySet(), "memory://")
	c.Assert(err, qt.IsNil)
	c.Cleanup(setup.closeReadinessRedisPinger)
	c.Assert(setup.params.StatusPageURL, qt.Equals, "https://status.example.com")

	cfg.StatusPageURL = "status.example.com"
	_, err = buildServerParams(&cfg, memory.NewFactorySet(), "memory://")
	c.Assert(err, qt.ErrorMatches, ".*invalid status page URL.*")
}
