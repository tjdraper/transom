package saving

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const (
	// containersTake is how long a save waits to hear what's mounted.
	containersTake = 500 * time.Millisecond

	largestList = 16 << 20
)

// ContainerSockets are where Docker, and what stands in for it, answers on this computer.
func ContainerSockets(home string) []string {
	sockets := []string{
		"/var/run/docker.sock",
		filepath.Join(home, ".docker/run/docker.sock"),
		filepath.Join(home, ".orbstack/run/docker.sock"),
		filepath.Join(home, ".colima/default/docker.sock"),
		"/run/podman/podman.sock",
	}
	if runtime := os.Getenv("XDG_RUNTIME_DIR"); runtime != "" {
		sockets = append(sockets, filepath.Join(runtime, "docker.sock"), filepath.Join(runtime, "podman/podman.sock"))
	}
	return sockets
}

// MountedIn lists what running containers have mounted from this computer. A file mounted by itself
// has to be written in place, since its container would keep the old one. One that doesn't answer is
// left out.
func MountedIn(ctx context.Context, sockets []string) map[string]bool {
	mounted := map[string]bool{}
	asked := map[string]bool{}
	for _, socket := range sockets {
		// One is often a link to another.
		resolved, err := filepath.EvalSymlinks(socket)
		if err != nil || asked[resolved] {
			continue
		}
		asked[resolved] = true
		for _, path := range mountedBy(ctx, resolved) {
			mounted[path] = true
			// Docker Desktop names some of the Mac's folders by where its own computer has them.
			if inner, found := strings.CutPrefix(path, "/host_mnt/"); found {
				mounted["/"+inner] = true
			}
			if resolved, err := filepath.EvalSymlinks(path); err == nil {
				mounted[resolved] = true
			}
		}
	}
	return mounted
}

func mountedBy(ctx context.Context, socket string) []string {
	ctx, cancel := context.WithTimeout(ctx, containersTake)
	defer cancel()
	transport := &http.Transport{
		DisableKeepAlives: true,
		DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return (&net.Dialer{}).DialContext(ctx, "unix", socket)
		},
	}
	// The address is never looked up, since every connection goes to the socket.
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://containers/containers/json", nil)
	if err != nil {
		return nil
	}
	answer, err := transport.RoundTrip(request)
	if err != nil {
		return nil
	}
	defer func() { _ = answer.Body.Close() }()
	var containers []struct {
		Mounts []struct{ Type, Source string }
	}
	if answer.StatusCode != http.StatusOK || json.NewDecoder(io.LimitReader(answer.Body, largestList)).Decode(&containers) != nil {
		return nil
	}
	var paths []string
	for _, container := range containers {
		for _, mount := range container.Mounts {
			if mount.Type == "bind" {
				paths = append(paths, mount.Source)
			}
		}
	}
	return paths
}
