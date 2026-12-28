package service

import (
	"bufio"
	"context"
	"fmt"
	"io"
	"log/slog"
	"os"
	"os/exec"
	"os/signal"
	"runtime/debug"
	"syscall"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/addresses"
	"github.com/tjdraper/transom/Runner/internal/command"
)

const (
	idleKind   = "TRANSOM_IDLE_KIND"
	idleFolder = "TRANSOM_IDLE_FOLDER"

	// idleFor is long enough for a timer that repeats every few seconds to stand out.
	idleFor = 20 * time.Second

	// extraSwitches is how many more context switches than Go's own count as idle. Each time a
	// repeating timer fires, it takes at least four.
	extraSwitches = 8

	// idleTries allows for something real happening meanwhile, such as an address changing. A
	// repeating timer fails every one.
	idleTries = 3
)

// The idle test starts this program again, as a process that does nothing but what's being measured.
func TestMain(m *testing.M) {
	if kind := os.Getenv(idleKind); kind != "" {
		os.Exit(beIdle(kind, os.Getenv(idleFolder)))
	}
	os.Exit(m.Run())
}

func TestAnIdleRunnerWakesNoMoreThanGoItself(t *testing.T) {
	t.Parallel()
	var idle, runner, ticking int
	for try := range idleTries {
		// Arrange
		folder := shortFolder(t)

		// Act
		counts := make(chan map[string]int, 3)
		for _, kind := range []string{"nothing", "runner", "ticking"} {
			go func() { counts <- map[string]int{kind: switchesWhileIdle(t, kind, folder)} }()
		}
		found := map[string]int{}
		for range 3 {
			for kind, count := range <-counts {
				found[kind] = count
			}
		}
		idle, runner, ticking = found["nothing"], found["runner"], found["ticking"]
		t.Logf("try %d: Go alone switched %d times, the runner %d, and one with a timer %d", try+1, idle, runner, ticking)

		// Assert
		if ticking-idle > extraSwitches && runner-idle <= extraSwitches {
			return
		}
	}
	if ticking-idle <= extraSwitches {
		t.Error("a repeating timer wasn't noticed, so this can't tell whether the runner has one")
	}
	if runner-idle > extraSwitches {
		t.Errorf("the runner switched %d times while idle, and Go alone %d", runner, idle)
	}
}

func switchesWhileIdle(t *testing.T, kind, folder string) int {
	//nolint:gosec // G204: this test's own program.
	command := exec.CommandContext(t.Context(), os.Args[0])
	command.Env = append(os.Environ(), idleKind+"="+kind, idleFolder+"="+folder)
	command.Stderr = os.Stderr
	// Closing it ends the process.
	stdin, err := command.StdinPipe()
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	stdout, err := command.StdoutPipe()
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	if err := command.Start(); err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	defer func() {
		_ = stdin.Close()
		_ = command.Wait()
	}()

	if !bufio.NewScanner(stdout).Scan() {
		t.Errorf("measuring %s: it never settled", kind)
		return 0
	}
	time.Sleep(time.Second)
	// Counted from outside. Asking the process would wake Go's own monitor, which can then switch some
	// 50 times before it sleeps again.
	before, err := contextSwitches(t.Context(), command.Process.Pid)
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	time.Sleep(idleFor)
	after, err := contextSwitches(t.Context(), command.Process.Pid)
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
	}
	return after - before
}

// beIdle does what's being measured, and says when it has settled.
func beIdle(kind, folder string) int {
	// As the real one has, since listening for signals takes a goroutine.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	switch kind {
	case "runner":
		if err := startIdleRunner(ctx, folder); err != nil {
			_, _ = fmt.Fprintln(os.Stderr, err)
			return 1
		}
	case "ticking":
		go func() {
			for range time.Tick(5 * time.Second) {
				continue
			}
		}()
	}
	// Go keeps waking for a while to give back the memory that starting up used, unless it's done now.
	debug.FreeOSMemory()
	time.Sleep(2 * time.Second)
	_, _ = fmt.Println("settled")
	_, _ = io.Copy(io.Discard, os.Stdin)
	return 0
}

// startIdleRunner also watches addresses, as a runner with an address chosen does, and has had a
// client that left.
func startIdleRunner(ctx context.Context, folder string) error {
	go func() {
		_ = Run(ctx, Options{DataFolder: folder, Version: "1.0", Log: slog.New(slog.DiscardHandler)})
	}()
	if _, err := addresses.Watch(ctx); err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	for range 500 {
		if _, err := command.Status(ctx, SocketPath(folder), self); err == nil {
			return nil
		}
		time.Sleep(10 * time.Millisecond)
	}
	return command.ErrNotRunning
}
