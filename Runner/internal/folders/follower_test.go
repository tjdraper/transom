package folders

import (
	"context"
	"io/fs"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// newFollower also returns what it has told. Its next reading of a folder is done by what's sent to instead.
func newFollower(t *testing.T) (follower *Follower, instead chan func() error, told chan []string) {
	t.Helper()
	lister := newLister()
	instead = make(chan func() error, 1)
	read := lister.read
	lister.read = func(path string) ([]fs.DirEntry, error) {
		select {
		case fail := <-instead:
			return nil, fail()
		default:
			return read(path)
		}
	}
	told = make(chan []string, 16)
	follower = NewFollower(lister, watching.New(), func(paths []string) { told <- paths })
	t.Cleanup(follower.Close)
	return follower, instead, told
}

func asking(path string, follow bool) protocol.ListFolders {
	return protocol.ListFolders{Folders: []protocol.KnownFolder{{Path: path}}, Follow: follow}
}

func follow(t *testing.T, follower *Follower, path string) {
	t.Helper()
	result, refusal := follower.List(t.Context(), asking(path, true))
	if refusal != nil || result.Folders[0].Error != nil || result.Folders[0].NotWatched != nil {
		t.Fatalf("got %+v, %v", result, refusal)
	}
}

func expectTold(t *testing.T, told <-chan []string, folder string) {
	t.Helper()
	select {
	case paths := <-told:
		if len(paths) != 1 || paths[0] != folder {
			t.Errorf("got %v", paths)
		}
	case <-time.After(10 * time.Second):
		t.Error("the change wasn't told")
	}
}

func TestACancelledListingLeavesTheOthersFollowing(t *testing.T) {
	for name, follows := range map[string]bool{"one that follows": true, "one that doesn't": false} {
		t.Run(name, func(t *testing.T) {
			// Arrange
			folder := t.TempDir()
			follower, instead, told := newFollower(t)
			follow(t, follower, folder)
			answered := make(chan struct{})
			ctx, cancel := context.WithCancel(t.Context())
			instead <- func() error {
				cancel()
				<-answered
				return nil
			}

			// Act
			_, refusal := follower.List(ctx, asking(folder, follows))
			close(answered)
			must(t, os.WriteFile(filepath.Join(folder, "Cart.php"), nil, 0o600))

			// Assert
			if refusal == nil || refusal.Code != protocol.CodeCancelled {
				t.Errorf("got %v", refusal)
			}
			expectTold(t, told, folder)
		})
	}
}

func TestAListingThatDoesNotFollowLeavesTheOthersFollowing(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	follower, instead, told := newFollower(t)
	follow(t, follower, folder)
	instead <- func() error { return fs.ErrPermission }

	// Act
	result, refusal := follower.List(t.Context(), asking(folder, false))
	must(t, os.WriteFile(filepath.Join(folder, "Cart.php"), nil, 0o600))

	// Assert
	if refusal != nil || result.Folders[0].Error == nil {
		t.Errorf("got %+v, %v", result, refusal)
	}
	expectTold(t, told, folder)
}

func TestAFolderThatIsGoneIsNoLongerFollowed(t *testing.T) {
	// Arrange
	folder := filepath.Join(t.TempDir(), "shop")
	must(t, os.Mkdir(folder, 0o700))
	follower, _, told := newFollower(t)
	follow(t, follower, folder)
	must(t, os.Remove(folder))
	expectTold(t, told, folder)

	// Act
	result, refusal := follower.List(t.Context(), asking(folder, true))

	// Assert
	if refusal != nil || result.Folders[0].Error == nil || result.Folders[0].Error.Code != protocol.CodeNotFound {
		t.Errorf("got %+v, %v", result, refusal)
	}
	follower.mu.Lock()
	defer follower.mu.Unlock()
	if len(follower.followed) != 0 {
		t.Error("it's still followed")
	}
}
