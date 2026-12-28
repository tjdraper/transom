// Package languages reads the language modules in Languages/.
package languages

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"path"
	"strings"
)

// Module describes one language.
type Module struct {
	Name       string   `json:"name"`
	Extensions []string `json:"extensions"`
	FileNames  []string `json:"fileNames"`
}

// Load reads the module in each folder of modules.
func Load(modules fs.FS) ([]Module, error) {
	manifests, err := fs.Glob(modules, "*/module.json")
	if err != nil {
		return nil, fmt.Errorf("finding language modules: %w", err)
	}
	loaded := make([]Module, 0, len(manifests))
	claimed := map[string]string{}
	for _, manifest := range manifests {
		folder := path.Dir(manifest)
		module, err := read(modules, manifest)
		if err != nil {
			return nil, fmt.Errorf("language module %s: %w", folder, err)
		}
		for _, claim := range module.claims() {
			if other, taken := claimed[claim]; taken {
				return nil, fmt.Errorf("language modules %s and %s both claim %s", other, folder, claim)
			}
			claimed[claim] = folder
		}
		loaded = append(loaded, module)
	}
	return loaded, nil
}

func read(modules fs.FS, manifest string) (Module, error) {
	file, err := modules.Open(manifest)
	if err != nil {
		return Module{}, err
	}
	defer func() { _ = file.Close() }()

	// A misspelled field would otherwise be ignored without a word.
	decoder := json.NewDecoder(file)
	decoder.DisallowUnknownFields()
	var module Module
	if err := decoder.Decode(&module); err != nil {
		return Module{}, fmt.Errorf("reading module.json: %w", err)
	}
	return module, module.validate()
}

func (module Module) validate() error {
	if module.Name == "" {
		return errors.New("it has no name")
	}
	if len(module.claims()) == 0 {
		return errors.New("it has no extensions or file names")
	}
	for _, extension := range module.Extensions {
		if extension == "" || strings.HasPrefix(extension, ".") || extension != strings.ToLower(extension) {
			return fmt.Errorf("extension %q isn't lowercase without a dot", extension)
		}
	}
	return nil
}

func (module Module) claims() []string {
	claims := make([]string, 0, len(module.Extensions)+len(module.FileNames))
	for _, extension := range module.Extensions {
		claims = append(claims, "."+extension)
	}
	return append(claims, module.FileNames...)
}
