package files

import (
	"context"
	"os"
	"path/filepath"
	"sync"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// sendAtMost is how large a piece can be.
const sendAtMost = 1 << 20

// Uploads are the files one client is sending. Its requests about one of them have to come one at a time.
type Uploads struct {
	files *Files

	mu   sync.Mutex
	byID map[string]*upload
}

type upload struct {
	folder  string
	partial string
	forget  func()
	file    *os.File
	size    int64
}

// NewUploads is for a client that has just connected.
func (f *Files) NewUploads() *Uploads {
	return &Uploads{files: f, byID: map[string]*upload{}}
}

// Leave deletes what the client didn't finish.
func (u *Uploads) Leave() {
	u.mu.Lock()
	defer u.mu.Unlock()
	if len(u.byID) > 0 {
		u.files.log.Info("deleted what a client left half-sent", "files", len(u.byID))
	}
	for _, one := range u.byID {
		one.delete()
	}
	u.byID = nil
}

func (u *upload) delete() {
	_ = u.file.Close()
	// After it's put in place, there's nothing here.
	_ = os.Remove(u.partial)
	u.forget()
}

func (u *Uploads) find(id string) *upload {
	u.mu.Lock()
	defer u.mu.Unlock()
	return u.byID[id]
}

func (u *Uploads) drop(id string) {
	u.mu.Lock()
	defer u.mu.Unlock()
	if one := u.byID[id]; one != nil {
		one.delete()
		delete(u.byID, id)
	}
}

// Send takes the next piece of a file, or the first one.
func (u *Uploads) Send(ctx context.Context, asked protocol.SendFile) *protocol.Error {
	if asked.UploadID == "" || !isUsable(asked.Folder) || len(asked.Data) > sendAtMost {
		return protocol.InvalidParams()
	}
	folder := filepath.Clean(asked.Folder)
	if asked.Offset == 0 {
		if refusal := u.start(ctx, asked.UploadID, folder); refusal != nil {
			return refusal
		}
	}
	one := u.find(asked.UploadID)
	if one == nil || one.folder != folder || one.size != asked.Offset {
		return protocol.InvalidParams()
	}
	written, err := one.file.Write(asked.Data)
	one.size += int64(written)
	if err != nil {
		// Such as on a full disk, whose room it shouldn't go on taking.
		u.drop(asked.UploadID)
		return u.files.refusal(folder, err)
	}
	return nil
}

func (u *Uploads) start(ctx context.Context, id, folder string) *protocol.Error {
	u.drop(id)
	if refusal := u.files.access.Reach(ctx, folder); refusal != nil {
		return refusal
	}
	partial, forget, err := u.files.claim(folder)
	if err != nil {
		return u.files.refusal(folder, err)
	}
	//nolint:gosec // G302, G304: a project's files get the modes the user's own programs would give them.
	file, err := os.OpenFile(partial, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o666)
	if err != nil {
		forget()
		return u.files.refusal(folder, err)
	}
	u.mu.Lock()
	defer u.mu.Unlock()
	u.byID[id] = &upload{folder: folder, partial: partial, forget: forget, file: file}
	return nil
}

// Put puts a file in place once all of it has arrived. One that's refused can be put again.
func (u *Uploads) Put(ctx context.Context, asked protocol.PutFile) *protocol.Error {
	if !isUsable(asked.Path) {
		return protocol.InvalidParams()
	}
	path := filepath.Clean(asked.Path)
	one := u.find(asked.UploadID)
	if one == nil {
		return protocol.NotFound("upload", "Nothing has been sent for this.")
	}
	if one.folder != filepath.Dir(path) || path == one.folder || one.size != asked.Size {
		return protocol.InvalidParams()
	}
	if refusal := u.files.access.Reach(ctx, path); refusal != nil {
		return refusal
	}
	err := one.finish(asked)
	if err == nil {
		err = u.files.place(one.partial, path, asked.Placing)
	}
	if err != nil {
		return u.files.refusal(path, err)
	}
	u.drop(asked.UploadID)
	return nil
}

func (u *upload) finish(asked protocol.PutFile) error {
	if asked.Executable {
		info, err := u.file.Stat()
		if err != nil {
			return err //nolint:wrapcheck // WriteRefusal reads it.
		}
		// Whoever can read it can run it, as with a file that a compiler makes.
		if err := u.file.Chmod(info.Mode() | info.Mode().Perm()&0o444>>2); err != nil {
			return err //nolint:wrapcheck // The same.
		}
	}
	if asked.ModifiedAt != nil {
		if err := os.Chtimes(u.partial, *asked.ModifiedAt, *asked.ModifiedAt); err != nil {
			return err //nolint:wrapcheck // The same.
		}
	}
	// Go's own Sync has a Mac empty the disk's cache too, which takes far too long for thousands of
	// files. This is enough for the bytes to go before the name.
	return unix.Fsync(int(u.file.Fd())) //nolint:wrapcheck,gosec // G115: a descriptor is an int.
}
