package service

import (
	"context"
	"fmt"
	"os/exec"
	"strconv"
	"strings"
)

// contextSwitches has top read them, since macOS tells only a C program about another process's.
func contextSwitches(ctx context.Context, process int) (int, error) {
	//nolint:gosec // G204: a process this test started.
	output, err := exec.CommandContext(ctx, "/usr/bin/top", "-l", "1", "-pid", strconv.Itoa(process), "-stats", "csw").Output()
	if err != nil {
		return 0, fmt.Errorf("running top: %w", err)
	}
	lines := strings.Split(strings.TrimSpace(string(output)), "\n")
	// It adds a sign to a count that has changed.
	count, err := strconv.Atoi(strings.Trim(lines[len(lines)-1], " +-"))
	if err != nil {
		return 0, fmt.Errorf("reading what top says: %w", err)
	}
	return count, nil
}
