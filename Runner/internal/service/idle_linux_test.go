package service

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
)

var switchCounts = regexp.MustCompile(`(?m)^(?:non)?voluntary_ctxt_switches:\s*(\d+)$`)

func contextSwitches(_ context.Context, process int) (int, error) {
	threads, err := filepath.Glob(fmt.Sprintf("/proc/%d/task/*/status", process))
	if err != nil || len(threads) == 0 {
		return 0, fmt.Errorf("process %d has no threads: %w", process, err)
	}
	total := 0
	for _, thread := range threads {
		status, err := os.ReadFile(thread) //nolint:gosec // G304: a process this test started.
		if err != nil {
			return 0, fmt.Errorf("reading a thread's counts: %w", err)
		}
		for _, count := range switchCounts.FindAllSubmatch(status, -1) {
			switches, err := strconv.Atoi(string(count[1]))
			if err != nil {
				return 0, fmt.Errorf("reading a thread's counts: %w", err)
			}
			total += switches
		}
	}
	return total, nil
}
