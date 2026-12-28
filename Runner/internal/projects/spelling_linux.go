package projects

import "path/filepath"

// spelled gives a folder's path with no links, so two paths to one folder are one project.
func spelled(path string) (string, error) {
	return filepath.EvalSymlinks(path) //nolint:wrapcheck // Refusal reads it.
}
