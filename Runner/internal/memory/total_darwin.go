package memory

import "golang.org/x/sys/unix"

// Total is how many bytes this computer has, or 0 when it doesn't say.
func Total() int64 {
	size, err := unix.SysctlUint64("hw.memsize")
	if err != nil {
		return 0
	}
	return int64(size) //nolint:gosec // G115: no computer has as much as it takes to overflow this.
}
