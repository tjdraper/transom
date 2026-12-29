// Package spelling gives paths as the file system itself writes them, so one file has one path.
package spelling

/*
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/param.h>
#include <unistd.h>

static int transom_spelled(const char *path, char *spelled) {
	int folder = open(path, O_EVTONLY | O_CLOEXEC);
	if (folder < 0) {
		return errno;
	}
	int failure = fcntl(folder, F_GETPATH, spelled) == -1 ? errno : 0;
	close(folder);
	return failure;
}
*/
import "C"

import (
	"syscall"
	"unsafe"
)

// Of gives the path of a file or a folder as the disk has it, with no links, and in the case it was
// made with. FSEvents uses the same one.
func Of(path string) (string, error) {
	name := C.CString(path)
	defer C.free(unsafe.Pointer(name))
	var found [C.MAXPATHLEN]C.char
	if failure := C.transom_spelled(name, &found[0]); failure != 0 {
		return "", syscall.Errno(failure)
	}
	return C.GoString(&found[0]), nil
}
