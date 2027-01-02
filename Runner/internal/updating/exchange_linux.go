package updating

import "golang.org/x/sys/unix"

func exchange(one, other string) error {
	return unix.Renameat2(unix.AT_FDCWD, one, unix.AT_FDCWD, other, unix.RENAME_EXCHANGE) //nolint:wrapcheck // Only whether it worked matters.
}
