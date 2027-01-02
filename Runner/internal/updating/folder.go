package updating

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"errors"
	"fmt"
	"io"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"
)

// program is the binary's name, in a folder that has the tarball's own name.
const (
	program       = "transom"
	tarballFolder = "transom"
)

// shipped is everything Scripts/package-runner.sh puts in the folder.
var shipped = []string{program, "Languages", "LICENSE", "ThirdPartyNotices.txt"}

// checkFolder refuses a folder with anything that isn't from a tarball, such as ~/bin, since an update
// replaces all of it.
func checkFolder(folder string) error {
	entries, err := os.ReadDir(folder)
	if err != nil {
		return fmt.Errorf("looking at the folder transom is in: %w", err)
	}
	for _, entry := range entries {
		if !slices.Contains(shipped, entry.Name()) {
			return fmt.Errorf("an update replaces the whole folder transom is in, and %s has something else in it, %q. "+
				"Install transom in a folder of its own first", folder, entry.Name())
		}
	}
	return nil
}

// unpack writes the tarball's one folder as folder. It takes only files and folders, and nothing that
// would land anywhere else.
func unpack(tarball []byte, folder string) error {
	unzipped, err := gzip.NewReader(bytes.NewReader(tarball))
	if err != nil {
		return fmt.Errorf("unpacking the update: %w", err)
	}
	if err := makeFolder(folder); err != nil {
		return err
	}
	archive := tar.NewReader(unzipped)
	for {
		header, err := archive.Next()
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return fmt.Errorf("unpacking the update: %w", err)
		}
		name, isInside := strings.CutPrefix(path.Clean(header.Name), tarballFolder)
		if !isInside || (name != "" && name[0] != '/') || !filepath.IsLocal(header.Name) {
			return fmt.Errorf("the update has %q in it, which is outside its folder", header.Name)
		}
		target := filepath.Join(folder, filepath.FromSlash(name))
		switch header.Typeflag {
		case tar.TypeDir:
			err = makeFolder(target)
		case tar.TypeReg:
			err = writeFile(target, archive, header.Mode&0o100 != 0)
		default:
			err = fmt.Errorf("the update has %q in it, which isn't a file or a folder", header.Name)
		}
		if err != nil {
			return err
		}
	}
}

func makeFolder(folder string) error {
	if err := os.MkdirAll(folder, 0o755); err != nil { //nolint:gosec // G301: the modes the tarball has.
		return fmt.Errorf("unpacking the update: %w", err)
	}
	return nil
}

func writeFile(target string, contents io.Reader, isProgram bool) error {
	if err := makeFolder(filepath.Dir(target)); err != nil {
		return err
	}
	mode := os.FileMode(0o644)
	if isProgram {
		mode = 0o755
	}
	file, err := os.OpenFile(target, os.O_CREATE|os.O_EXCL|os.O_WRONLY, mode) //nolint:gosec // G304: it's in the folder being made.
	if err != nil {
		return fmt.Errorf("unpacking the update: %w", err)
	}
	_, err = io.Copy(file, contents)
	// On the disk before the old one goes, or losing power could leave neither.
	if err := errors.Join(err, file.Sync(), file.Close()); err != nil {
		return fmt.Errorf("unpacking the update: %w", err)
	}
	return nil
}

// trade puts each folder where the other was. Where the disk can't do that at once, there's a moment
// with no folder.
func trade(installed, other string) error {
	if exchange(installed, other) == nil {
		return nil
	}
	return tradeInSteps(installed, other)
}

func tradeInSteps(installed, other string) error {
	aside := other + ".aside"
	if err := os.Rename(installed, aside); err != nil {
		return fmt.Errorf("moving the old folder: %w", err)
	}
	if err := os.Rename(other, installed); err != nil {
		return errors.Join(fmt.Errorf("putting the new folder in its place: %w", err), os.Rename(aside, installed))
	}
	if err := os.Rename(aside, other); err != nil {
		return fmt.Errorf("moving the old folder: %w", err)
	}
	return nil
}
