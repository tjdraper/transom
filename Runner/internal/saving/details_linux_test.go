package saving

import (
	"bytes"
	"errors"
	"path/filepath"
	"testing"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/rope"
)

// These are access lists as the kernel has them: a version, then a tag, permissions, and an ID each.
func accessList(reader byte) []byte {
	none := []byte{0xFF, 0xFF, 0xFF, 0xFF}
	list := []byte{2, 0, 0, 0}
	list = append(append(list, 1, 0, 6, 0), none...)
	list = append(list, 2, 0, 4, 0, reader, 0, 0, 0)
	list = append(append(list, 4, 0, 0, 0), none...)
	list = append(append(list, 0x10, 0, 4, 0), none...)
	return append(append(list, 0x20, 0, 0, 0), none...)
}

func TestReplacingKeepsAnAccessListAndTakesNoneFromTheFolder(t *testing.T) {
	for _, hasOne := range []bool{true, false} {
		// Arrange
		path, _ := fileWith(t, "old\n")
		if err := unix.Setxattr(filepath.Dir(path), "system.posix_acl_default", accessList(77), 0); errors.Is(err, unix.ENOTSUP) {
			t.Skip("this disk has no access lists")
		}
		if hasOne {
			must(t, unix.Setxattr(path, "system.posix_acl_access", accessList(88), 0))
		}

		// Act
		_, _, err := Replace(path, rope.New("new\n"), identityAt(t, path), unclaimed)

		// Assert
		must(t, err)
		value := make([]byte, 256)
		size, err := unix.Getxattr(path, "system.posix_acl_access", value)
		if hasOne && (err != nil || !bytes.Equal(value[:size], accessList(88))) || !hasOne && !errors.Is(err, unix.ENODATA) {
			t.Errorf("with a list %t, it has %v, %v", hasOne, value[:max(size, 0)], err)
		}
	}
}
