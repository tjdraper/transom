package access

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func onAMac(home string) *Access {
	access := New(home)
	access.IsMac = true
	access.Patience = 20 * time.Millisecond
	return access
}

func TestAFolderMacOSRefusesSaysWhereToAllowIt(t *testing.T) {
	tests := map[string]struct{ path, folder, setting string }{
		"in Documents":        {"/Users/sam/Documents/shop/src", "/Users/sam/Documents", filesAndFolders},
		"the Desktop itself":  {"/Users/sam/Desktop", "/Users/sam/Desktop", filesAndFolders},
		"in another case":     {"/users/sam/downloads/shop", "/Users/sam/Downloads", filesAndFolders},
		"on another disk":     {"/Volumes/Work/shop", "/Volumes/Work", filesAndFolders},
		"in iCloud Drive":     {"/Users/sam/Library/Mobile Documents/shop", "/Users/sam/Library/Mobile Documents", filesAndFolders},
		"in the system's own": {"/Users/sam/Library/Mail", "/Users/sam/Library/Mail", fullDiskAccess},
		"only a like name":    {"/Users/sam/Documents2", "/Users/sam/Documents2", fullDiskAccess},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			_, refusal := Read(t.Context(), onAMac("/Users/sam"), test.path, func() (int, error) { return 0, syscall.EPERM })

			// Assert
			expectNeedsAccess(t, refusal, test.folder, test.setting)
		})
	}
}

func TestAGuardedFolderIsFoundThroughALink(t *testing.T) {
	// Arrange
	home, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(filepath.Join(home, "Documents"), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink("Documents", filepath.Join(home, "work")); err != nil {
		t.Fatal(err)
	}

	// Act
	_, refusal := Read(t.Context(), onAMac(home), filepath.Join(home, "work"), func() (int, error) { return 0, syscall.EPERM })

	// Assert
	expectNeedsAccess(t, refusal, filepath.Join(home, "Documents"), filesAndFolders)
}

func TestMacOSIsAskedOnlyOnceUntilItIsAnswered(t *testing.T) {
	// Arrange
	var attempts atomic.Int32
	answered := make(chan struct{})
	access := onAMac("/Users/sam")
	read := func() (int, error) {
		attempts.Add(1)
		<-answered
		return 7, nil
	}

	// Act
	_, first := Read(t.Context(), access, "/Users/sam/Documents/shop", read)
	_, second := Read(t.Context(), access, "/Users/sam/Documents", read)
	change := access.Reach(t.Context(), "/Users/sam/Documents/shop/a")
	during := attempts.Load()
	close(answered)
	access.Patience = 10 * time.Second
	value, after := Read(t.Context(), access, "/Users/sam/Documents", read)

	// Assert
	for _, refusal := range []*protocol.Error{first, second, change} {
		expectNeedsAccess(t, refusal, "/Users/sam/Documents", filesAndFolders)
	}
	if during != 1 {
		t.Errorf("opened the folder %d times while macOS was asking", during)
	}
	if after != nil || value != 7 {
		t.Errorf("once allowed, got %v, %v", value, after)
	}
}

func expectNeedsAccess(t *testing.T, refusal *protocol.Error, folder, setting string) {
	t.Helper()
	if refusal == nil || refusal.Code != protocol.CodeUnreadable {
		t.Fatalf("got %v", refusal)
	}
	var data struct{ Reason, Folder, Setting string }
	if err := json.Unmarshal(refusal.Data, &data); err != nil {
		t.Fatal(err)
	}
	if data.Reason != "needsAccess" || data.Folder != folder || data.Setting != setting {
		t.Errorf("got %+v", data)
	}
}
