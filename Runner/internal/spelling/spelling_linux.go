// Package spelling gives paths as the file system itself writes them, so one file has one path.
package spelling

import "path/filepath"

// Of gives the path of a file or a folder with no links.
func Of(path string) (string, error) {
	return filepath.EvalSymlinks(path) //nolint:wrapcheck // Refusal reads it.
}
