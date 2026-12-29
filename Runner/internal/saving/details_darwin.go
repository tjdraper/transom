package saving

/*
#include <copyfile.h>
#include <errno.h>
#include <string.h>
#include <sys/acl.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <unistd.h>

static int transom_keep_acl(int from, int to) {
	acl_t list = acl_get_fd_np(from, ACL_TYPE_EXTENDED);
	if (list == NULL) {
		if (errno == ENOTSUP) {
			return 0;
		}
		if (errno != ENOENT) {
			return errno;
		}
		// The new file can have got one from its folder.
		acl_t inherited = acl_get_fd_np(to, ACL_TYPE_EXTENDED);
		if (inherited == NULL) {
			return 0;
		}
		acl_free(inherited);
		list = acl_init(1);
		if (list == NULL) {
			return errno;
		}
	}
	int failure = acl_set_fd_np(to, list, ACL_TYPE_EXTENDED) == 0 ? 0 : errno;
	acl_free(list);
	return failure;
}

static int transom_keep_details(int from, int to) {
	struct stat old, made;
	if (fstat(from, &old) != 0 || fstat(to, &made) != 0) {
		return errno;
	}
	if ((old.st_uid != made.st_uid || old.st_gid != made.st_gid) && fchown(to, old.st_uid, old.st_gid) != 0) {
		return errno;
	}
	if (fcopyfile(from, to, NULL, COPYFILE_XATTR) != 0) {
		return errno;
	}
	if (fchmod(to, old.st_mode & 07777) != 0) {
		return errno;
	}
	int failure = transom_keep_acl(from, to);
	if (failure != 0) {
		return failure;
	}
	unsigned int flags = old.st_flags & (UF_HIDDEN | UF_NODUMP);
	if (flags != 0 && fchflags(to, flags) != 0) {
		return errno;
	}
	// When it was made is only shown to people, and some disks don't have it.
	struct attrlist list;
	memset(&list, 0, sizeof list);
	list.bitmapcount = ATTR_BIT_MAP_COUNT;
	list.commonattr = ATTR_CMN_CRTIME;
	(void)fsetattrlist(to, &list, &old.st_birthtimespec, sizeof old.st_birthtimespec, 0);
	// Setting an early one can bring the time it was modified back with it.
	(void)futimes(to, NULL);
	return 0;
}
*/
import "C"

import (
	"io/fs"
	"os"

	"golang.org/x/sys/unix"
)

// keepDetails gives made the old file's owner, group, permissions, access list, and extended
// attributes. When the system won't allow all of it, the file has to be written in place.
func keepDetails(path string, made *os.File, _ fs.FileInfo) error {
	old, err := os.Open(path) //nolint:gosec // G304: a client can name any file its user can write to.
	if err != nil {
		return ErrInPlace
	}
	defer func() { _ = old.Close() }()
	if C.transom_keep_details(C.int(old.Fd()), C.int(made.Fd())) != 0 { //nolint:gosec // G115: a file descriptor fits in an int.
		return ErrInPlace
	}
	return nil
}

func exchange(one, other string) error {
	return unix.RenamexNp(one, other, unix.RENAME_SWAP) //nolint:wrapcheck // WriteRefusal reads it.
}
