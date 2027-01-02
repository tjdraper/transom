package updating

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"context"
	"crypto/ed25519"
	"crypto/tls"
	"encoding/base64"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

type entry struct {
	name string
	body string
	kind byte
}

// site is a made-up place with releases, and a computer with one installed.
type site struct {
	t        *testing.T
	server   *httptest.Server
	files    map[string][]byte
	key      ed25519.PrivateKey
	updater  Updater
	restarts []string
	// failures are what the next restarts answer.
	failures []error
}

func newSite(t *testing.T) *site {
	t.Helper()
	public, private, err := ed25519.GenerateKey(nil)
	if err != nil {
		t.Fatal(err)
	}
	s := &site{t: t, files: map[string][]byte{}, key: private}
	s.server = httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/plain" {
			http.Redirect(w, r, "http://"+s.server.Listener.Addr().String()+"/runner.tar.gz", http.StatusFound)
			return
		}
		contents, ok := s.files[r.URL.Path]
		if !ok {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write(contents)
	}))
	s.server.StartTLS()
	t.Cleanup(s.server.Close)
	folder := filepath.Join(t.TempDir(), "lib", "transom")
	write(t, filepath.Join(folder, "transom"), "old")
	write(t, filepath.Join(folder, "Languages", "gone.json"), "old")
	s.updater = Updater{
		Feed: s.server.URL + "/feed.xml", PublicKey: base64.StdEncoding.EncodeToString(public), Version: "2027.1",
		Program: filepath.Join(folder, "transom"), Say: func(string) {}, processor: "x86_64",
		transport: s.server.Client().Transport,
		Restart: func(_ context.Context, program string) (bool, error) {
			s.restarts = append(s.restarts, read(t, program))
			if len(s.failures) == 0 {
				return true, nil
			}
			failure := s.failures[0]
			s.failures = s.failures[1:]
			return true, failure
		},
	}
	return s
}

func (s *site) sign(data []byte) string {
	return base64.StdEncoding.EncodeToString(ed25519.Sign(s.key, data))
}

// publish lists 2027.2, whose download is the tarball.
func (s *site) publish(tarball []byte) {
	s.files["/runner.tar.gz"] = tarball
	s.list(item("2027.2", "linux-x86_64", s.server.URL+"/runner.tar.gz", len(tarball), s.sign(tarball)))
}

func (s *site) list(items ...string) {
	contents := []byte(listed(items...))
	s.files["/feed.xml"] = fmt.Appendf(contents, "%sedSignature: %s\nlength: %d\n-->\n", signaturePrefix, s.sign(contents), len(contents))
}

func listed(items ...string) string {
	return `<?xml version="1.0"?><rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>` +
		strings.Join(items, "") + "</channel></rss>\n"
}

func item(version, system, url string, length int, signature string) string {
	return fmt.Sprintf(`<item><sparkle:version>%s</sparkle:version>`+
		`<enclosure sparkle:os="%s" url="%s" length="%d" sparkle:edSignature="%s"/></item>`, version, system, url, length, signature)
}

func tarballOf(t *testing.T, entries ...entry) []byte {
	t.Helper()
	var packed bytes.Buffer
	zipped := gzip.NewWriter(&packed)
	archive := tar.NewWriter(zipped)
	for _, e := range entries {
		header := &tar.Header{Name: e.name, Typeflag: e.kind, Mode: 0o755, Size: int64(len(e.body))}
		if e.kind == tar.TypeSymlink || e.kind == tar.TypeLink {
			header.Linkname, header.Size = e.body, 0
		}
		if err := archive.WriteHeader(header); err != nil {
			t.Fatal(err)
		}
		if header.Size > 0 {
			if _, err := archive.Write([]byte(e.body)); err != nil {
				t.Fatal(err)
			}
		}
	}
	if err := errors.Join(archive.Close(), zipped.Close()); err != nil {
		t.Fatal(err)
	}
	return packed.Bytes()
}

func programSaying(version string) entry {
	return entry{"transom/transom", "#!/bin/sh\necho 'transom " + version + " (protocol 1)'\n", tar.TypeReg}
}

func releaseTarball(t *testing.T, version string) []byte {
	t.Helper()
	return tarballOf(t, entry{"transom/", "", tar.TypeDir}, programSaying(version), entry{"transom/Languages/new.json", "new", tar.TypeReg})
}

func write(t *testing.T, path, text string) {
	t.Helper()
	if err := errors.Join(os.MkdirAll(filepath.Dir(path), 0o700), os.WriteFile(path, []byte(text), 0o600)); err != nil {
		t.Fatal(err)
	}
}

func read(t *testing.T, path string) string {
	t.Helper()
	text, err := os.ReadFile(path) //nolint:gosec // G304: in the test's own folder.
	if err != nil {
		t.Fatal(err)
	}
	return string(text)
}

// names is everything in the folder the installed one is in, which has nothing else before an update.
func (s *site) names() []string {
	s.t.Helper()
	var names []string
	root := filepath.Dir(filepath.Dir(s.updater.Program))
	err := filepath.WalkDir(root, func(path string, entry os.DirEntry, err error) error {
		if err == nil && !entry.IsDir() {
			name, _ := filepath.Rel(root, path)
			names = append(names, name)
		}
		return err
	})
	if err != nil {
		s.t.Fatal(err)
	}
	return names
}

func (s *site) expectUnchanged() {
	s.t.Helper()
	if names := s.names(); !slices.Equal(names, []string{"transom/Languages/gone.json", "transom/transom"}) {
		s.t.Errorf("there's %q", names)
	}
	if program := read(s.t, s.updater.Program); program != "old" {
		s.t.Errorf("the program is %q", program)
	}
}

func TestUpdateReplacesTheWholeFolderAndRestartsTheRunner(t *testing.T) {
	// Arrange
	s := newSite(t)
	s.publish(releaseTarball(t, "2027.2"))

	// Act
	said, err := s.updater.Update(t.Context())

	// Assert
	if err != nil || said != "Installed Transom 2027.2, and restarted the runner.\n" {
		t.Fatalf("got %q, %v", said, err)
	}
	if names := s.names(); !slices.Equal(names, []string{"transom/Languages/new.json", "transom/transom"}) {
		t.Errorf("there's %q", names)
	}
	if len(s.restarts) != 1 || !strings.Contains(s.restarts[0], "2027.2") {
		t.Errorf("restarted %q", s.restarts)
	}
}

func TestTheOldOneIsPutBackWhenTheNewRunnerCannotStart(t *testing.T) {
	// Arrange
	s := newSite(t)
	s.publish(releaseTarball(t, "2027.2"))
	s.failures = []error{errors.New("no luck")}

	// Act
	_, err := s.updater.Update(t.Context())

	// Assert
	if err == nil || !strings.Contains(err.Error(), "the old one was put back: no luck") {
		t.Errorf("got %v", err)
	}
	s.expectUnchanged()
	if len(s.restarts) != 2 || s.restarts[1] != "old" {
		t.Errorf("restarted %q", s.restarts)
	}
}

func TestUpdateRefuses(t *testing.T) {
	tests := map[string]struct {
		arrange func(s *site)
		reason  string
	}{
		"a feed with no signature": {func(s *site) {
			s.files["/feed.xml"] = []byte(listed())
		}, errFeedSignature.Error()},
		"a feed changed after it was signed": {func(s *site) {
			s.files["/feed.xml"] = bytes.Replace(s.files["/feed.xml"], []byte("2027.2"), []byte("2027.3"), 1)
		}, errFeedSignature.Error()},
		"a download changed after it was signed": {func(s *site) {
			signature := s.sign(s.files["/runner.tar.gz"])
			s.files["/runner.tar.gz"] = releaseTarball(s.t, "2027.3")
			s.list(item("2027.2", "linux-x86_64", s.server.URL+"/runner.tar.gz", len(s.files["/runner.tar.gz"]), signature))
		}, errDownloadSignature.Error()},
		"another key": {func(s *site) {
			public, _, _ := ed25519.GenerateKey(nil)
			s.updater.PublicKey = base64.StdEncoding.EncodeToString(public)
		}, errFeedSignature.Error()},
		"an older release under a new name": {func(s *site) {
			s.publish(releaseTarball(s.t, "2026.9"))
		}, "the download isn't Transom 2027.2"},
		"a download over plain HTTP": {func(s *site) {
			tarball := s.files["/runner.tar.gz"]
			address := strings.Replace(s.server.URL, "https:", "http:", 1) + "/runner.tar.gz"
			s.list(item("2027.2", "linux-x86_64", address, len(tarball), s.sign(tarball)))
		}, errNotHTTPS.Error()},
		"a redirect to plain HTTP": {func(s *site) {
			tarball := s.files["/runner.tar.gz"]
			s.list(item("2027.2", "linux-x86_64", s.server.URL+"/plain", len(tarball), s.sign(tarball)))
		}, errNotHTTPS.Error()},
		"a download larger than listed": {func(s *site) {
			tarball := s.files["/runner.tar.gz"]
			s.list(item("2027.2", "linux-x86_64", s.server.URL+"/runner.tar.gz", len(tarball)-1, s.sign(tarball)))
		}, "larger than it should be"},
		"a file outside the folder": {func(s *site) {
			s.publish(tarballOf(s.t, programSaying("2027.2"), entry{"transom/../../escaped", "x", tar.TypeReg}))
		}, "outside its folder"},
		"a file beside the folder": {func(s *site) {
			s.publish(tarballOf(s.t, programSaying("2027.2"), entry{"transom-extra/file", "x", tar.TypeReg}))
		}, "outside its folder"},
		"an absolute path": {func(s *site) {
			s.publish(tarballOf(s.t, entry{"/transom/transom", "x", tar.TypeReg}))
		}, "outside its folder"},
		"a link": {func(s *site) {
			s.publish(tarballOf(s.t, programSaying("2027.2"), entry{"transom/Languages", "/etc", tar.TypeSymlink}))
		}, "isn't a file or a folder"},
		"a build that isn't a release": {func(s *site) {
			s.updater.Version = "2027.1-3-gabc1234"
		}, errNotRelease.Error()},
		"a build with no feed": {func(s *site) {
			s.updater.Feed = ""
		}, errNoFeed.Error()},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			s := newSite(t)
			s.publish(releaseTarball(t, "2027.2"))
			test.arrange(s)

			// Act
			_, err := s.updater.Update(t.Context())

			// Assert
			if err == nil || !strings.Contains(err.Error(), test.reason) {
				t.Errorf("got %v", err)
			}
			s.expectUnchanged()
			if len(s.restarts) > 0 {
				t.Error("the runner was restarted")
			}
		})
	}
}

func TestUpdateLeavesAFolderWithAnythingElseAlone(t *testing.T) {
	// Arrange
	s := newSite(t)
	s.publish(releaseTarball(t, "2027.2"))
	mine := filepath.Join(filepath.Dir(s.updater.Program), "my-script")
	write(t, mine, "mine")

	// Act
	_, err := s.updater.Update(t.Context())

	// Assert
	if err == nil || !strings.Contains(err.Error(), `"my-script"`) {
		t.Errorf("got %v", err)
	}
	if read(t, mine) != "mine" || read(t, s.updater.Program) != "old" {
		t.Error("the folder changed")
	}
}

func TestTheNetworkNeedsTLS13(t *testing.T) {
	// Arrange
	s := newSite(t)
	older := httptest.NewUnstartedServer(s.server.Config.Handler)
	older.TLS = &tls.Config{MaxVersion: tls.VersionTLS12} //nolint:gosec // G402: it's what has to be refused.
	older.StartTLS()
	defer older.Close()
	transport, ok := secureTransport().(*http.Transport)
	if !ok {
		t.Fatal("it isn't an ordinary transport")
	}
	transport.TLSClientConfig.RootCAs = older.Client().Transport.(*http.Transport).TLSClientConfig.RootCAs //nolint:errcheck,forcetypeassert // httptest always makes one.

	// Act
	_, err := get(t.Context(), transport, older.URL+"/feed.xml", largestFeed)

	// Assert
	if err == nil || !strings.Contains(err.Error(), "protocol version") {
		t.Errorf("got %v", err)
	}
}

func TestCheckOnlyLooks(t *testing.T) {
	tests := map[string]struct {
		listed []string
		said   string
	}{
		"a newer one":             {[]string{"2026.12", "2027.10", "2027.9"}, "Transom 2027.10 is out, and this is 2027.1. To install it, run `transom update`.\n"},
		"a patch":                 {[]string{"2027.1.1", "2027.1"}, "Transom 2027.1.1 is out, and this is 2027.1. To install it, run `transom update`.\n"},
		"only this one and older": {[]string{"2027.1", "2026.40"}, "Transom 2027.1 is the newest.\n"},
		"something else":          {[]string{"2028.1-beta"}, "Transom 2027.1 is the newest.\n"},
		"none":                    {nil, "Transom 2027.1 is the newest.\n"},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			s := newSite(t)
			var items []string
			for _, version := range test.listed {
				items = append(items, item(version, "linux-x86_64", "https://example.com/it", 1, ""))
			}
			s.list(append(items, item("2029.1", "linux-aarch64", "https://example.com/it", 1, ""))...)

			// Act
			said, err := s.updater.Check(t.Context())

			// Assert
			if err != nil || said != test.said {
				t.Errorf("got %q, %v", said, err)
			}
			s.expectUnchanged()
		})
	}
}

func TestFoldersTradePlacesWhereTheDiskCannotDoItAtOnce(t *testing.T) {
	// Arrange
	root := t.TempDir()
	one, other := filepath.Join(root, "one"), filepath.Join(root, "other")
	write(t, filepath.Join(one, "file"), "1")
	write(t, filepath.Join(other, "file"), "2")

	// Act
	err := tradeInSteps(one, other)

	// Assert
	if err != nil || read(t, filepath.Join(one, "file")) != "2" || read(t, filepath.Join(other, "file")) != "1" {
		t.Errorf("got %v", err)
	}
}
