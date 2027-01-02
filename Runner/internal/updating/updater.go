// Package updating replaces a runner that was installed from its tarball with the newest release, for
// `transom update`. On the Mac, the app brings the runner with it.
package updating

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

var (
	errNoFeed     = errors.New("this copy was built without a place to look for updates. Update it the way it was installed")
	errNotRelease = errors.New("this copy isn't a release, so it doesn't update itself. Install a release over it")
)

// Updater updates the folder a copy of transom is in.
type Updater struct {
	// Feed is the address of the list of releases, and PublicKey is what both it and the downloads are
	// signed with, in base64. A release has them built in.
	Feed      string
	PublicKey string
	// Version is this copy's, and Program is the path to it, without links.
	Version string
	Program string
	// Restart has the runner that runs Program start again, and reports whether there is one.
	Restart func(ctx context.Context, program string) (bool, error)
	Say     func(text string)

	// transport is the network, except in tests.
	transport http.RoundTripper
	processor string
}

// Check says whether there's a newer release.
func (u Updater) Check(ctx context.Context) (string, error) {
	newest, err := u.newest(ctx)
	if err != nil {
		return "", err
	}
	if newest == nil {
		return u.isNewest(), nil
	}
	return fmt.Sprintf("Transom %s is out, and this is %s. To install it, run `transom update`.\n", newest.version, u.Version), nil
}

// Update installs the newest release, and has the runner start again as that. When the runner can't,
// the old one is put back. Unsaved edits are on the disk before anyone hears they're kept, so stopping
// the runner loses none.
func (u Updater) Update(ctx context.Context) (string, error) {
	newest, err := u.newest(ctx)
	if err != nil {
		return "", err
	}
	if newest == nil {
		return u.isNewest(), nil
	}
	folder := filepath.Dir(u.Program)
	if filepath.Base(u.Program) != program {
		return "", fmt.Errorf("this copy is called %q. An update needs it to be called %s", filepath.Base(u.Program), program)
	}
	if err := checkFolder(folder); err != nil {
		return "", err
	}
	// Beside the folder, so that it's on the same disk, and so that not being allowed to write there
	// comes before the download.
	work, err := os.MkdirTemp(filepath.Dir(folder), ".transom-update-")
	if err != nil {
		return "", fmt.Errorf("making room for the update: %w", err)
	}
	defer func() { _ = os.RemoveAll(work) }()

	u.Say(fmt.Sprintf("Downloading Transom %s…\n", newest.version))
	fresh := filepath.Join(work, tarballFolder)
	if err := u.fetch(ctx, *newest, fresh); err != nil {
		return "", err
	}
	if err := trade(folder, fresh); err != nil {
		return "", err
	}
	// Control-C from here on would leave the new folder with the old runner.
	ctx = context.WithoutCancel(ctx)
	restarted, err := u.Restart(ctx, u.Program)
	if err != nil {
		return "", u.putBack(ctx, folder, fresh, err)
	}
	if !restarted {
		return fmt.Sprintf("Installed Transom %s. No runner was running from here, so none was restarted.\n", newest.version), nil
	}
	return fmt.Sprintf("Installed Transom %s, and restarted the runner.\n", newest.version), nil
}

func (u Updater) putBack(ctx context.Context, folder, old string, cause error) error {
	if err := trade(folder, old); err != nil {
		return fmt.Errorf("the new runner didn't start, and the old one couldn't be put back: %w", errors.Join(cause, err))
	}
	if _, err := u.Restart(ctx, u.Program); err != nil {
		return fmt.Errorf("the new runner didn't start. The old one was put back, and didn't start either: %w", errors.Join(cause, err))
	}
	return fmt.Errorf("the new runner didn't start, so the old one was put back: %w", cause)
}

func (u Updater) isNewest() string {
	return fmt.Sprintf("Transom %s is the newest.\n", u.Version)
}

func (u Updater) newest(ctx context.Context) (*release, error) {
	if u.Feed == "" || u.PublicKey == "" {
		return nil, errNoFeed
	}
	if !isRelease(u.Version) {
		return nil, errNotRelease
	}
	data, err := get(ctx, u.network(), u.Feed, largestFeed)
	if err != nil {
		return nil, fmt.Errorf("looking for updates: %w", err)
	}
	listed, err := signedPart(data, u.PublicKey)
	if err != nil {
		return nil, err
	}
	processor := u.processor
	if processor == "" {
		processor = processorName(runtime.GOARCH)
	}
	return newestRelease(listed, processor, u.Version)
}

// fetch makes a folder of the release, and checks that it's really that one and runs here.
func (u Updater) fetch(ctx context.Context, wanted release, folder string) error {
	if wanted.length <= 0 || wanted.length > largestDownload {
		return errors.New("the list of releases gives the download an impossible size")
	}
	tarball, err := get(ctx, u.network(), wanted.url, wanted.length)
	if err != nil {
		return fmt.Errorf("downloading the update: %w", err)
	}
	if err := verify(tarball, wanted.signature, u.PublicKey, errDownloadSignature); err != nil {
		return err
	}
	if err := unpack(tarball, folder); err != nil {
		return err
	}
	return checkVersion(ctx, filepath.Join(folder, program), wanted.version)
}

// checkVersion keeps an older release, which has a good signature too, from being passed off as a new one.
func checkVersion(ctx context.Context, program, version string) error {
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	said, err := exec.CommandContext(ctx, program, "version").Output() //nolint:gosec // G204: its signature was checked.
	if err != nil {
		return fmt.Errorf("the update doesn't run on this computer, so it wasn't installed: %w", err)
	}
	if words := strings.Fields(string(said)); len(words) < 2 || words[1] != version {
		return fmt.Errorf("the download isn't Transom %s, so it wasn't installed", version)
	}
	return nil
}

func (u Updater) network() http.RoundTripper {
	if u.transport != nil {
		return u.transport
	}
	return secureTransport()
}

// processorName is what the tarballs call a processor.
func processorName(architecture string) string {
	switch architecture {
	case "amd64":
		return "x86_64"
	case "arm64":
		return "aarch64"
	default:
		return architecture
	}
}
