package saving

import (
	"io/fs"
	"syscall"
)

func linksTo(info fs.FileInfo) uint64 {
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok {
		return 1
	}
	return uint64(stat.Nlink) //nolint:unconvert // Its size differs between systems.
}

// HasSeveralNames reports whether a file has hard links.
func HasSeveralNames(info fs.FileInfo) bool {
	return linksTo(info) > 1
}
