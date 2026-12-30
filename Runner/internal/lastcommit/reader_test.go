package lastcommit

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/repositories"
)

type sample struct {
	t         *testing.T
	home, top string
}

func newSample(t *testing.T, arguments ...string) sample {
	t.Helper()
	top, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	s := sample{t: t, home: t.TempDir(), top: top}
	s.git(append([]string{"init", "-q", "-b", "main"}, arguments...)...)
	return s
}

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func (s sample) command(folder string, arguments ...string) *exec.Cmd {
	command := exec.CommandContext(s.t.Context(), "git", arguments...) //nolint:gosec // G204: the test's own arguments.
	command.Dir = folder
	command.Env = []string{
		"HOME=" + s.home, "PATH=" + os.Getenv("PATH"), "GIT_CONFIG_NOSYSTEM=1", "GIT_AUTHOR_NAME=Sam", "GIT_AUTHOR_EMAIL=sam@example.com",
		"GIT_COMMITTER_NAME=Sam", "GIT_COMMITTER_EMAIL=sam@example.com",
	}
	return command
}

func (s sample) git(arguments ...string) string {
	s.t.Helper()
	return s.gitIn(s.top, arguments...)
}

func (s sample) gitIn(folder string, arguments ...string) string {
	s.t.Helper()
	command := s.command(folder, arguments...)
	var problems bytes.Buffer
	command.Stderr = &problems
	output, err := command.Output()
	if err != nil {
		s.t.Fatalf("git %v: %v\n%s", arguments, err, problems.String())
	}
	return string(output)
}

func (s sample) write(path, text string) {
	s.t.Helper()
	path = filepath.Join(s.top, path)
	must(s.t, os.MkdirAll(filepath.Dir(path), 0o700))
	must(s.t, os.WriteFile(path, []byte(text), 0o600))
}

func (s sample) commit(message string) {
	s.t.Helper()
	s.git("add", "-A")
	s.git("commit", "-qm", message)
}

func (s sample) reader() *Reader {
	reached := access.New(s.home)
	user := repositories.NewUser(reached)
	return &Reader{Access: reached, User: user, Rules: &ignoring.Finder{User: user, Projects: func() []string { return nil }}}
}

func (s sample) read(path string) protocol.CommittedText {
	s.t.Helper()
	repository, found, refusal := s.reader().Find(s.t.Context(), path)
	if refusal != nil {
		s.t.Fatalf("%s was refused: %v", path, refusal)
	}
	if !found {
		return protocol.CommittedText{State: noRepository}
	}
	text, refusal := s.reader().Read(s.t.Context(), repository, path)
	if refusal != nil {
		s.t.Fatalf("%s was refused: %v", path, refusal)
	}
	return text
}

func (s sample) expect(path, state, text string) {
	s.t.Helper()
	found := s.read(path)
	got := ""
	if found.Text != nil {
		got = *found.Text
	}
	if found.State != state || got != text || (found.Text != nil) != (state == committed) {
		s.t.Errorf("%s: got %q %.80q, want %q %.80q", path, found.State, got, state, text)
	}
}

func (s sample) in(path string) string { return filepath.Join(s.top, path) }

var kinds = map[string][]string{
	"SHA-1":                   {"--object-format=sha1", "--ref-format=files"},
	"SHA-256":                 {"--object-format=sha256", "--ref-format=files"},
	"SHA-1 with a reftable":   {"--object-format=sha1", "--ref-format=reftable"},
	"SHA-256 with a reftable": {"--object-format=sha256", "--ref-format=reftable"},
}

func TestTheLastCommitsTextInEveryKindOfRepository(t *testing.T) {
	for kind, arguments := range kinds {
		t.Run(kind, func(t *testing.T) {
			t.Parallel()
			// Arrange
			s := newSample(t, arguments...)
			long := strings.Repeat("a line that takes up some room\n", 2000)
			s.write("src/Cart.php", "one\n")
			s.write(".git/info/exclude", "*.log\n")
			s.expect(s.in("src/Cart.php"), isNew, "")
			s.expect(s.in("src/debug.log"), ignored, "")
			s.write("long.txt", long)
			s.commit("One")

			// Act and assert
			s.expect(s.in("src/Cart.php"), committed, "one\n")
			s.write("src/Cart.php", "two\n")
			s.write("long.txt", long+"more\n")
			s.expect(s.in("src/Cart.php"), committed, "one\n")
			s.commit("Two")
			s.expect(s.in("src/Cart.php"), committed, "two\n")

			// Once packed, the long file is kept as what changed in it.
			s.git("gc", "-q", "--aggressive", "--prune=now")
			s.expect(s.in("long.txt"), committed, long+"more\n")

			s.git("switch", "-q", "-c", "feature/deep/branch", "HEAD~1")
			s.expect(s.in("long.txt"), committed, long)
			s.git("checkout", "-q", "--detach", "main")
			s.expect(s.in("src/Cart.php"), committed, "two\n")
			// Enough branches for a reftable to need several blocks.
			tip := strings.TrimSpace(s.git("rev-parse", "main"))
			var branches strings.Builder
			for i := range 300 {
				fmt.Fprintf(&branches, "create refs/heads/a/%d %s\n", i, tip)
			}
			making := s.command(s.top, "update-ref", "--stdin")
			making.Stdin = strings.NewReader(branches.String())
			must(t, making.Run())
			s.git("switch", "-q", "a/7")
			s.expect(s.in("src/Cart.php"), committed, "two\n")
			must(t, os.Remove(s.in("src/Cart.php")))
			s.expect(s.in("src/Cart.php"), committed, "two\n")

			// A worktree has its own HEAD, and shares everything else.
			worktree := filepath.Join(t.TempDir(), "worktree")
			s.git("worktree", "add", "-q", "-b", "elsewhere", worktree, "main~1")
			s.expect(filepath.Join(worktree, "src/Cart.php"), committed, "one\n")
			// This borrows its objects from the first.
			borrowing := filepath.Join(t.TempDir(), "borrowing")
			s.git("clone", "-q", "--shared", "-b", "main", s.top, borrowing)
			s.expect(filepath.Join(borrowing, "src/Cart.php"), committed, "two\n")
		})
	}
}

func TestEveryOtherState(t *testing.T) {
	// Arrange
	s := newSample(t)
	s.write(".gitignore", "vendor\n*.log\n")
	s.write(".gitattributes", "*.png filter=lfs\n*.id ident\n")
	s.write("logo.png", "version https://git-lfs.github.com/spec/v1\n")
	s.write("plain.id", "text\n")
	s.write("filled.id", "$Id$\n")
	s.write("binary", "a\x00b")
	s.write("large.txt", strings.Repeat("x", largestText+1))
	s.write("most.txt", strings.Repeat("x", largestText))
	must(t, os.Symlink("plain.id", s.in("link")))
	must(t, os.Symlink("gone", s.in("broken")))
	s.write("forced.log", "kept\n")
	s.git("add", "-f", "forced.log")
	s.commit("One")

	// Act and assert
	s.expect(s.in("a.php"), isNew, "")
	s.expect(s.in("none/a.php"), isNew, "")
	s.expect(s.in("plain.id/a.php"), isNew, "")
	s.expect(s.in("vendor/a.php"), ignored, "")
	s.expect(s.in("x.log"), ignored, "")
	s.expect(s.in("forced.log"), committed, "kept\n")
	s.expect(s.in("logo.png"), filtered, "")
	s.expect(s.in("plain.id"), committed, "text\n")
	s.expect(s.in("filled.id"), filtered, "")
	s.expect(s.in("binary"), filtered, "")
	s.expect(s.in("large.txt"), tooLarge, "")
	s.expect(s.in("most.txt"), committed, strings.Repeat("x", largestText))
	s.expect(s.in("link"), committed, "text\n")
	s.expect(s.in("broken"), filtered, "")
	s.expect(filepath.Join(t.TempDir(), "a"), noRepository, "")
}

func TestTheLineEndingsAreTheOnesGitWouldCheckOut(t *testing.T) {
	texts := map[string]string{
		"lf": "one\ntwo\n", "crlf": "one\r\ntwo\r\n", "mixed": "one\r\ntwo\n", "lone": "one\rtwo\n", "none": "one", "controls": "\x01\x02\x03\n", "end": "one\n\x1a",
	}
	settings := [][]string{
		nil, {"core.autocrlf=true"}, {"core.autocrlf=input"}, {"core.eol=crlf"}, {"core.eol=lf", "core.autocrlf=true"},
	}
	lines := []string{
		"", "* text", "* text=auto", "* -text", "* eol=crlf", "* eol=lf", "* text eol=crlf", "* text=auto eol=crlf", "* -text eol=crlf",
		"* crlf", "* -crlf", "* crlf=input", "* binary", "* text=auto\n*.x -text\nlf.x text eol=crlf", "[attr]dos text eol=crlf\n* dos",
		"* text eol=crlf\n* !eol", "\"l\\146.x\" text eol=crlf", "/lf.x eol=crlf", "nowhere/* eol=crlf",
	}
	for i, options := range settings {
		t.Run(fmt.Sprint(options), func(t *testing.T) {
			t.Parallel()
			// Arrange
			s := newSample(t)
			s.write(".gitattributes", "* -text\n")
			for name, text := range texts {
				s.write(name+".x", text)
			}
			s.commit("One")
			for _, option := range options {
				name, value, _ := strings.Cut(option, "=")
				s.git("config", name, value)
			}
			for _, attributes := range lines {
				s.write(".gitattributes", attributes+"\n")
				for name := range texts {
					// Act
					want := s.git("cat-file", "--filters", "HEAD:"+name+".x")

					// Assert
					found := s.read(s.in(name + ".x"))
					if found.Text == nil || *found.Text != want {
						t.Errorf("settings %d, %q, %s: got %+v, want %q", i, attributes, name, found, want)
					}
				}
			}
		})
	}
}

func TestARepositoryThatCannotBeReadSaysSo(t *testing.T) {
	tests := map[string]func(s sample){
		"an object format of the future": func(s sample) {
			s.git("config", "core.repositoryFormatVersion", "1")
			s.git("config", "extensions.objectFormat", "sha512")
		},
		"a store of the future": func(s sample) { s.git("config", "extensions.refStorage", "cloud") },
		"no objects":            func(s sample) { must(s.t, os.RemoveAll(s.in(".git/objects"))) },
		"a branch outside the repository": func(s sample) {
			must(s.t, os.WriteFile(s.in(".git/HEAD"), []byte("ref: refs/../../../secret\n"), 0o600))
		},
		"a branch that leads to itself": func(s sample) {
			must(s.t, os.WriteFile(s.in(".git/refs/heads/main"), []byte("ref: refs/heads/main\n"), 0o600))
		},
	}
	for name, damage := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			s := newSample(t)
			s.write("a", "one\n")
			s.commit("One")

			// Act
			damage(s)

			// Assert
			s.expect(s.in("a"), unavailable, "")
		})
	}
}

func TestNothingARepositoryNamesIsRun(t *testing.T) {
	// Arrange
	s := newSample(t)
	ran := filepath.Join(t.TempDir(), "ran")
	script := filepath.Join(t.TempDir(), "run")
	must(t, os.WriteFile(script, []byte("#!/bin/sh\necho \"$0 $*\" >> '"+ran+"'\ncat\n"), 0o700)) //nolint:gosec // G306: it has to run.
	s.write("a.txt", "one\n")
	s.write("b.txt", "missing\n")
	s.commit("One")
	missing := strings.TrimSpace(s.git("rev-parse", "HEAD:b.txt"))
	s.write(".gitattributes", "* filter=evil diff=evil merge=evil\nb.txt !filter\n")
	s.commit("Two")
	hooks := filepath.Dir(script)
	for _, hook := range []string{
		"post-checkout", "post-index-change", "reference-transaction", "fsmonitor-watchman", "pre-auto-gc", "post-commit", "pre-commit",
	} {
		must(t, os.Symlink(script, filepath.Join(hooks, hook)))
	}
	for name, value := range map[string]string{
		"core.hooksPath": hooks, "core.fsmonitor": script, "core.pager": script, "core.editor": script, "core.askPass": script,
		"core.sshCommand": script, "core.gitProxy": script, "core.alternateRefsCommand": script, "credential.helper": script,
		"diff.external": script, "diff.evil.command": script, "diff.evil.textconv": script, "merge.evil.driver": script,
		"filter.evil.clean": script, "filter.evil.smudge": script, "filter.evil.process": script, "filter.evil.required": "true",
		"gpg.program": script, "gpg.ssh.program": script, "gpg.ssh.defaultKeyCommand": script, "sequence.editor": script,
		"interactive.diffFilter": script, "pager.cat-file": script, "alias.cat-file": "!" + script, "log.showSignature": "true",
		"trace2.eventTarget": script, "uploadpack.packObjectsHook": script, "trailer.evil.cmd": script, "hook.evil.command": script,
		"hook.evil.event": "post-index-change", "remote.origin.url": "ext::" + script, "remote.origin.uploadpack": script,
		"remote.origin.promisor": "true", "remote.origin.partialclonefilter": "blob:none", "protocol.ext.allow": "always",
		"extensions.partialClone": "origin", "core.repositoryFormatVersion": "1",
	} {
		s.git("config", name, value)
	}
	must(t, os.RemoveAll(s.in(".git/objects/"+missing[:2]+"/"+missing[2:])))
	must(t, os.RemoveAll(ran))

	// Act
	s.expect(s.in("a.txt"), filtered, "")
	s.expect(s.in("b.txt"), unavailable, "")
	s.expect(s.in("new.txt"), isNew, "")
	s.reader().Rules.For(s.top).Ignores("a.txt", false)

	// Assert
	if text, err := os.ReadFile(ran); err == nil { //nolint:gosec // G304: the test's own.
		t.Errorf("the repository ran something: %s", text)
	}
	// Git itself does run it, or this would prove nothing.
	_ = s.command(s.top, "status").Run()
	if _, err := os.Stat(ran); err != nil {
		t.Error("the trap doesn't work")
	}
}

// What isn't in the program can't be reached by any setting, including one Git adds later.
func TestReadingARepositoryNeedsNoWayToRunOrFetch(t *testing.T) {
	// Act
	output, err := exec.CommandContext(t.Context(), "go", "list", "-deps", ".", "../ignoring", "../folders", "../watching").Output()

	// Assert
	must(t, err)
	for name := range strings.Lines(string(output)) {
		switch strings.TrimSpace(name) {
		case "os/exec", "net", "net/http", "plugin":
			t.Errorf("it's built with %s", name)
		}
	}
}
