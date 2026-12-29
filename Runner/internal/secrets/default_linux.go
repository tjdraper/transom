package secrets

import "path/filepath"

// For is where a program keeps the keys that go with its data folder.
func For(dataFolder string) Store {
	return Files{Folder: filepath.Join(dataFolder, "keys")}
}
