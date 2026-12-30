package memory

import "golang.org/x/sys/unix"

// Total is how many bytes this computer has, or 0 when it doesn't say.
func Total() int64 {
	var info unix.Sysinfo_t
	if unix.Sysinfo(&info) != nil {
		return 0
	}
	return int64(info.Totalram) * int64(info.Unit) //nolint:gosec // G115: no computer has as much as it takes to overflow this.
}
