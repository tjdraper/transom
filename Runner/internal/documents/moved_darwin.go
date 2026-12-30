package documents

/*
#include <errno.h>
#include <stdlib.h>
#include <sys/fsgetpath.h>
#include <sys/mount.h>
#include <sys/param.h>

static int transom_path_of(const char *folder, uint64_t file, char *path) {
	struct statfs disk;
	if (statfs(folder, &disk) != 0) {
		return errno;
	}
	return fsgetpath(path, MAXPATHLEN, &disk.f_fsid, file) < 0 ? errno : 0;
}
*/
import "C"

import (
	"os"
	"path/filepath"
	"strings"
	"unsafe"

	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/saving"
)

// movedTo asks the system where a file is now, by its number. One in the trash was deleted.
func movedTo(path string, identity saving.Identity) (string, bool) {
	folder := filepath.Dir(path)
	for !isFolder(folder) && folder != filepath.Dir(folder) {
		folder = filepath.Dir(folder)
	}
	name := C.CString(folder)
	defer C.free(unsafe.Pointer(name))
	var found [C.MAXPATHLEN]C.char
	if C.transom_path_of(name, C.uint64_t(identity.Inode), &found[0]) != 0 { //nolint:gosec // G115: it's the system's own number.
		return "", false
	}
	moved := C.GoString(&found[0])
	info, err := os.Lstat(moved)
	if err != nil || moved == path || !info.Mode().IsRegular() || saving.IdentityOf(info) != identity || isTrash(moved) || files.IsPartial(moved) {
		return "", false
	}
	return moved, true
}

func isTrash(path string) bool {
	for part := range strings.SplitSeq(path, "/") {
		if part == ".Trash" || part == ".Trashes" || strings.HasPrefix(part, ".Trash-") {
			return true
		}
	}
	return strings.Contains(path, "/share/Trash/")
}

func isFolder(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.IsDir()
}
