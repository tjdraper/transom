package files

/*
#cgo CFLAGS: -x objective-c -fobjc-arc
#cgo LDFLAGS: -framework Foundation
#include <copyfile.h>
#include <errno.h>
#include <stdlib.h>
#import <Foundation/Foundation.h>

// Returns 0, an errno, or -1 when the disk has no trash. The caller frees trashed, which is where it is now.
static int transom_trash(const char *path, char **trashed) {
	@autoreleasepool {
		NSURL *url = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil];
		NSURL *there = nil;
		NSError *error = nil;
		if ([NSFileManager.defaultManager trashItemAtURL:url resultingItemURL:&there error:&error]) {
			*trashed = there == nil ? NULL : strdup(there.fileSystemRepresentation);
			return 0;
		}
		if ([error.domain isEqualToString:NSCocoaErrorDomain] && error.code == NSFeatureUnsupportedError) {
			return -1;
		}
		for (NSError *cause = error; cause != nil; cause = cause.userInfo[NSUnderlyingErrorKey]) {
			if ([cause.domain isEqualToString:NSPOSIXErrorDomain]) {
				return (int)cause.code;
			}
		}
		return [error.domain isEqualToString:NSCocoaErrorDomain] && error.code == NSFileWriteNoPermissionError ? EACCES : EIO;
	}
}

static int transom_copy(const char *from, const char *to) {
	copyfile_flags_t flags = COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW | COPYFILE_EXCL | COPYFILE_CLONE;
	return copyfile(from, to, NULL, flags) == 0 ? 0 : errno;
}
*/
import "C"

import (
	"io/fs"
	"syscall"
	"unsafe"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

type systemTrash struct{}

func findTrash(string) trash {
	return systemTrash{}
}

func (systemTrash) take(path string) (string, error) {
	name := C.CString(path)
	defer C.free(unsafe.Pointer(name))
	var trashed *C.char
	code := C.transom_trash(name, &trashed) //nolint:gocritic // dupSubExpr: that's in what cgo makes of it.
	switch code {
	case 0:
		defer C.free(unsafe.Pointer(trashed))
		return C.GoString(trashed), nil
	case -1:
		return "", protocol.NoTrash()
	default:
		return "", syscall.Errno(code)
	}
}

// putBack works even while macOS keeps the runner from listing the trash.
func (systemTrash) putBack(trashed, path string) error {
	return Rename(trashed, path)
}

func renameWithoutReplacing(from, to string) error {
	return unix.RenamexNp(from, to, unix.RENAME_EXCL) //nolint:wrapcheck // WriteRefusal reads it.
}

// copyTo copies everything about a file or a folder, and shares its blocks where the disk can.
func copyTo(from, to string) error {
	source, target := C.CString(from), C.CString(to)
	defer C.free(unsafe.Pointer(source))
	defer C.free(unsafe.Pointer(target))
	if code := C.transom_copy(source, target); code != 0 {
		return syscall.Errno(code)
	}
	return nil
}

// Numbers are what the system knows a file by, and when anything about it last changed.
func Numbers(info fs.FileInfo) (device, file, changed int64) {
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok {
		return 0, 0, 0
	}
	return int64(stat.Dev), int64(stat.Ino), stat.Ctimespec.Nano() //nolint:gosec // G115: only compared.
}
