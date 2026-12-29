package languages

import (
	"os"
	"strings"
	"testing"
	"testing/fstest"
)

func TestLoadReadsEveryModuleTransomHas(t *testing.T) {
	const folder = "../../../Languages"
	entries, err := os.ReadDir(folder)
	if err != nil {
		t.Fatal(err)
	}
	folders := 0
	for _, entry := range entries {
		if entry.IsDir() {
			folders++
		}
	}
	modules, err := Load(os.DirFS(folder))
	if err != nil {
		t.Fatal(err)
	}
	if folders == 0 || len(modules) != folders {
		t.Errorf("read %d modules from %d folders", len(modules), folders)
	}
}

func TestLoadLetsAModuleClaimANameTwice(t *testing.T) {
	files := fstest.MapFS{"dotenv/module.json": &fstest.MapFile{
		Data: []byte(`{"name": "Env", "extensions": ["env"], "fileNames": [".env"]}`),
	}}
	if _, err := Load(files); err != nil {
		t.Error(err)
	}
}

func TestLoadRefuses(t *testing.T) {
	tests := map[string]struct {
		modules map[string]string
		reason  string
	}{
		"broken JSON":             {map[string]string{"go": `{`}, "reading module.json"},
		"a misspelled field":      {map[string]string{"go": `{"name": "Go", "extension": ["go"]}`}, "unknown field"},
		"no name":                 {map[string]string{"go": `{"extensions": ["go"]}`}, "no name"},
		"nothing claimed":         {map[string]string{"go": `{"name": "Go"}`}, "no extensions or file names"},
		"an extension with a dot": {map[string]string{"go": `{"name": "Go", "extensions": [".go"]}`}, "without a dot"},
		"two claims to one extension": {map[string]string{
			"c":           `{"name": "C", "extensions": ["h"]}`,
			"objective-c": `{"name": "Objective-C", "extensions": ["h"]}`,
		}, "c and objective-c both claim .h"},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			files := fstest.MapFS{}
			for folder, manifest := range test.modules {
				files[folder+"/module.json"] = &fstest.MapFile{Data: []byte(manifest)}
			}
			_, err := Load(files)
			if err == nil || !strings.Contains(err.Error(), test.reason) {
				t.Errorf("got %v, want an error with %q", err, test.reason)
			}
		})
	}
}
