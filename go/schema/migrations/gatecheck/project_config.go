package gatecheck

import (
	"errors"
	"io/fs"
	"maps"
	"os"
	"path"
	"slices"

	errxtrace "github.com/go-extras/errx/stacktrace"
	yaml "go.yaml.in/yaml/v3"
)

// projectConfigNames are the project config files Ptah reads from the
// directory it runs in: ./ptah.yaml and ./atlas.hcl, with no walk up to a
// parent (ptah.run/config/projectconfig). ptah.yml is not read by Ptah
// v0.41; it is refused too, so a later Ptah that reads it finds none.
var projectConfigNames = []string{"ptah.yaml", "ptah.yml", "atlas.hcl"}

// ProjectConfigs reports each Ptah or Atlas project config that can change
// the lint policy outside .ptah-lint.yaml: a `lint` section of ptah.yaml or a
// `lint` block of atlas.hcl disables rules for every migration of the run.
//
// In lintDir, the directory the lint steps run in, any project config is
// refused. In repoRoot the repository keeps a ptah.yaml for the plain CLI,
// which migration-plan.yml runs from there; it is refused only when it has a
// `lint` section, at the top or in an env. An atlas.hcl or ptah.yml in
// repoRoot is refused.
func ProjectConfigs(lintDir, repoRoot string) ([]Finding, error) {
	var findings []Finding
	for _, name := range projectConfigNames {
		exists, err := fileExists(os.DirFS(lintDir), name)
		if err != nil {
			return nil, err
		}
		if exists {
			findings = append(findings, Finding{
				File: path.Join(lintDir, name),
				Message: "Ptah reads this project config from the directory Migrations Lint runs in, " +
					"where it can turn lint rules off outside " + PolicyFile,
			})
		}
	}
	for _, name := range projectConfigNames {
		message, err := rootConfigProblem(repoRoot, name)
		if err != nil {
			return nil, err
		}
		if message != "" {
			findings = append(findings, Finding{File: path.Join(repoRoot, name), Message: message})
		}
	}
	return findings, nil
}

// rootConfigProblem says what is wrong with the project config name in the
// repository root, or returns an empty string when nothing is.
func rootConfigProblem(repoRoot, name string) (string, error) {
	raw, err := fs.ReadFile(os.DirFS(repoRoot), name)
	if errors.Is(err, fs.ErrNotExist) {
		return "", nil
	}
	if err != nil {
		return "", errxtrace.Wrap("failed to read "+name, err)
	}
	if name != "ptah.yaml" {
		return "a project config here can turn lint rules off outside " + PolicyFile +
			" for a Ptah run from the repository root", nil
	}
	var config struct {
		Lint any            `yaml:"lint"`
		Env  map[string]any `yaml:"env"`
	}
	if err := yaml.Unmarshal(raw, &config); err != nil {
		return "", errxtrace.Wrap("failed to parse "+name, err)
	}
	sections := []string{}
	if config.Lint != nil {
		sections = append(sections, "lint")
	}
	for _, env := range slices.Sorted(maps.Keys(config.Env)) {
		if settings, ok := config.Env[env].(map[string]any); ok && settings["lint"] != nil {
			sections = append(sections, "env."+env+".lint")
		}
	}
	if len(sections) == 0 {
		return "", nil
	}
	return "the " + sections[0] + " section can turn lint rules off outside " + PolicyFile +
		" for a Ptah run from the repository root; lint policy belongs in " + PolicyFile, nil
}
