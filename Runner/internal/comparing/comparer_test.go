package comparing

import (
	"bytes"
	"fmt"
	"log/slog"
	"math/rand/v2"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/watching"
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

func (s sample) git(arguments ...string) {
	s.t.Helper()
	s.gitIn(s.top, arguments...)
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

func (s sample) in(path string) string { return filepath.Join(s.top, path) }

func (s sample) write(path, text string) {
	s.t.Helper()
	must(s.t, os.MkdirAll(filepath.Dir(s.in(path)), 0o700))
	must(s.t, os.WriteFile(s.in(path), []byte(text), 0o600))
}

func (s sample) commit(message string) {
	s.t.Helper()
	s.git("add", "-A")
	s.git("commit", "-qm", message)
}

// following is a project that's watched and compared, as the runner does for an app that shows it.
type following struct {
	*Listener

	t    *testing.T
	root string
	told chan struct{}
}

func (s sample) comparer(watcher *watching.Watcher) *Comparer {
	reached := access.New(s.home)
	user := repositories.NewUser(reached)
	return &Comparer{
		Access: reached, User: user, Watcher: watcher, Log: slog.New(slog.DiscardHandler),
		Rules: &ignoring.Finder{User: user, Projects: func() []string { return []string{s.top} }},
	}
}

func (s sample) follow(root string) *following {
	s.t.Helper()
	watcher := watching.New()
	comparer := s.comparer(watcher)
	f := &following{t: s.t, root: root, told: make(chan struct{}, 1)}
	f.Listener = comparer.Listen(root, func() {
		select {
		case f.told <- struct{}{}:
		default:
		}
	})
	stop, err := watcher.Tree(root, comparer.Rules, f.Hear)
	must(s.t, err)
	s.t.Cleanup(func() { stop(); f.Close() })
	return f
}

// marks are every mark in the project, by path, as "changed" or "new". Folders end with a slash.
func (f *following) marks() map[string]string {
	found := map[string]string{}
	var add func(folder string)
	add = func(folder string) {
		changed, added, _ := f.In(filepath.Join(f.root, folder))
		for mark, names := range map[string][]string{"changed": changed, "new": added} {
			for _, name := range names {
				path := filepath.Join(folder, name)
				if info, err := os.Lstat(filepath.Join(f.root, path)); err == nil && info.IsDir() {
					found[path+"/"] = mark
					add(path)
				} else {
					found[path] = mark
				}
			}
		}
	}
	add("")
	return found
}

// expect waits for the marks to be as wanted, since the system takes a moment to tell of a change.
func (f *following) expect(what string, want map[string]string) {
	f.t.Helper()
	giveUp := time.After(5 * time.Second)
	for {
		got := f.marks()
		if fmt.Sprint(got) == fmt.Sprint(want) {
			return
		}
		select {
		case <-f.told:
		case <-giveUp:
			f.t.Fatalf("after %s: got\n%v\nwant\n%v", what, got, want)
		}
	}
}

// status is what git status says, in the same form.
func (s sample) status(root string) map[string]string {
	s.t.Helper()
	found := map[string]string{}
	mark := func(path, mark string) {
		for above := filepath.Dir(path); ; above = filepath.Dir(above) {
			if above != "." {
				if info, err := os.Lstat(filepath.Join(root, above)); err == nil && info.IsDir() && found[above+"/"] != "changed" {
					found[above+"/"] = mark
				}
			}
			if above == "." {
				break
			}
		}
		if info, err := os.Lstat(filepath.Join(root, path)); err == nil && !info.IsDir() {
			found[path] = mark
		}
	}
	committed := map[string]bool{}
	if s.command(root, "rev-parse", "-q", "--verify", "HEAD").Run() == nil {
		for name := range strings.SplitSeq(s.gitIn(root, "ls-tree", "-r", "-z", "--name-only", "HEAD"), "\x00") {
			committed[name] = true
		}
	}
	prefix := strings.TrimSpace(s.gitIn(root, "rev-parse", "--show-prefix"))
	lines := s.gitIn(root, "--no-optional-locks", "status", "--porcelain=v1", "-z", "-uall", "--no-renames", "--", ".")
	for line := range strings.SplitSeq(lines, "\x00") {
		if line == "" {
			continue
		}
		path := strings.TrimPrefix(line[3:], prefix)
		_, err := os.Lstat(filepath.Join(root, path))
		switch {
		case committed[path]:
			mark(path, "changed")
		case err == nil:
			mark(path, "new")
		}
	}
	return found
}

var kinds = map[string][]string{
	"SHA-1":                   {"--object-format=sha1", "--ref-format=files"},
	"SHA-256 with a reftable": {"--object-format=sha256", "--ref-format=reftable"},
}

// What matters is that it's what git status lists, whatever is done.
func TestTheMarksAreWhatGitStatusLists(t *testing.T) {
	for kind, arguments := range kinds {
		for _, version := range []string{"2", "4"} {
			t.Run(kind+", version "+version, func(t *testing.T) {
				t.Parallel()
				// Arrange
				s := newSample(t, arguments...)
				s.git("config", "index.version", version)
				s.write(".gitignore", "vendor\n*.log\n!kept.log\n/out/\n")
				s.write("vendor/pkg/a.php", "ignored\n")
				s.write("src/Cart.php", "one\n")
				s.write("src/deep/er/Item.php", "one\n")
				s.write("run.sh", "#!/bin/sh\n")
				must(t, os.Symlink("run.sh", s.in("link")))
				f := s.follow(s.top)
				check := func(what string) {
					t.Helper()
					f.expect(what, s.status(s.top))
				}

				// Act and assert
				check("starting with no commit")
				s.git("add", "-A")
				check("adding")
				s.commit("One")
				check("committing")
				s.write("src/Cart.php", "two\n")
				check("editing")
				s.write("src/Cart.php", "one\n")
				check("editing back")
				s.write("src/new/a b.php", "new\n")
				s.write("src/new/c.log", "ignored\n")
				check("making files")
				s.git("add", "-N", "src/new/a b.php")
				check("adding without the text")
				s.write("src/deep/er/Item.php", "two\n")
				s.git("add", "src")
				s.write("src/deep/er/Item.php", "three\n")
				check("staging and editing again")
				must(t, os.RemoveAll(s.in("src/deep")))
				check("deleting a folder")
				s.git("stash", "-q")
				check("stashing")
				s.git("stash", "pop", "-q")
				check("taking it back")
				s.git("reset", "-q", "--hard")
				check("resetting")
				must(t, os.Chmod(s.in("run.sh"), 0o700)) //nolint:gosec // G302: it's a program.
				must(t, os.Remove(s.in("link")))
				must(t, os.Symlink("src", s.in("link")))
				check("changing a mode and a link")
				s.commit("Two")
				check("committing those")
				s.git("switch", "-qc", "feature/other", "HEAD~1")
				check("switching branches")
				must(t, os.Rename(s.in("src"), s.in("lib")))
				check("renaming a folder")
				must(t, os.Rename(s.in("lib"), s.in("src")))
				check("renaming it back")
				s.git("rm", "-rq", "--cached", "src/deep")
				check("forgetting a folder")
				s.git("reset", "-q")
				s.write(".gitignore", "deep\n")
				check("ignoring something else")
				s.git("checkout", "-q", ".gitignore")
				s.write("out/forced.txt", "one\n")
				s.write("out/other.txt", "ignored\n")
				s.git("add", "-f", "out/forced.txt")
				check("adding an ignored file")
				s.git("commit", "-qm", "Three")
				check("committing it")
				must(t, os.Remove(s.in("run.sh")))
				s.write("run.sh/inside", "one\n")
				check("putting a folder in a file's place")
				s.git("switch", "-qf", "main")
				check("going back")
				must(t, os.RemoveAll(s.in("run.sh")))
				s.git("checkout", "-q", "--", ".")
				s.write("src/Cart.php", "theirs\n")
				s.commit("Four")
				s.git("switch", "-q", "feature/other")
				s.write("src/Cart.php", "ours\n")
				s.commit("Five")
				_ = s.command(s.top, "merge", "-q", "main").Run()
				check("a merge with a conflict")
				s.git("merge", "--abort")
				check("giving up on it")
				s.git("update-index", "--assume-unchanged", "src/Cart.php")
				s.write("src/Cart.php", "mine alone\n")
				check("editing what's assumed unchanged")
			})
		}
	}
}

// Whatever is done, in any order, and with no waiting in between.
func TestTheMarksAreRightAfterAnything(t *testing.T) {
	for seed := range uint64(6) {
		t.Run(fmt.Sprint(seed), func(t *testing.T) {
			t.Parallel()
			// Arrange
			s := newSample(t)
			random := rand.New(rand.NewPCG(seed, 7)) //nolint:gosec // G404: a test has to do the same every time.
			names := []string{"a", "b", "c.log", "x/a", "x/b", "x/y/a", "x/y/c.log", "z/a", "z/w/a", "vendor/a"}
			one := func() string { return names[random.IntN(len(names))] }
			s.write(".gitignore", "*.log\nvendor\n")
			s.commit("One")
			f := s.follow(s.top)
			steps := map[string]func(){
				"write": func() {
					path := one()
					for above := filepath.Dir(path); above != "."; above = filepath.Dir(above) {
						if info, err := os.Lstat(s.in(above)); err == nil && !info.IsDir() {
							return
						}
					}
					if info, err := os.Lstat(s.in(path)); err == nil && info.IsDir() {
						return
					}
					s.write(path, strings.Repeat("x", random.IntN(3)))
				},
				"remove":  func() { must(t, os.RemoveAll(s.in(one()))) },
				"folder":  func() { must(t, os.RemoveAll(s.in(filepath.Dir("./"+one())+"/y"))) },
				"move":    func() { _ = os.Rename(s.in("x"), s.in("z/x")); _ = os.Rename(s.in("z/w"), s.in("x")) },
				"add":     func() { s.git("add", "-A") },
				"force":   func() { _ = s.command(s.top, "add", "-f", one()).Run() },
				"commit":  func() { s.git("commit", "-qm", "More", "--allow-empty") },
				"reset":   func() { s.git("reset", "-q", "--hard", "HEAD") },
				"back":    func() { _ = s.command(s.top, "checkout", "-qf", "HEAD~1").Run() },
				"unstage": func() { s.git("reset", "-q") },
				"ignore":  func() { s.write(".gitignore", []string{"*.log\n", "x/y\n", "vendor\n/z\n", ""}[random.IntN(4)]) },
				"status":  func() { s.git("status") },
				"lose track": func() {
					f.Hear(watching.TreeChange{Event: watching.RulesChanged, Folder: s.top})
					f.Hear(watching.TreeChange{Event: watching.Below, Folder: s.top})
				},
			}
			kinds := slices.Sorted(func(yield func(string) bool) {
				for kind := range steps {
					if !yield(kind) {
						return
					}
				}
			})

			// Act and assert
			var done []string
			for range 25 {
				for range 1 + random.IntN(5) {
					kind := kinds[random.IntN(len(kinds))]
					steps[kind]()
					done = append(done, kind)
				}
				f.expect(strings.Join(done, ", "), s.status(s.top))
			}
		})
	}
}

func TestOnlyAPartOfARepositoryCanBeTheProject(t *testing.T) {
	t.Parallel()
	// Arrange
	s := newSample(t)
	s.write(".gitignore", "*.log\n")
	s.write("web/src/a", "one\n")
	s.write("api/a", "one\n")
	s.commit("One")
	s.write("api/a", "two\n")
	s.write("web/src/b.log", "ignored\n")
	f := s.follow(s.in("web"))

	// Act and assert
	f.expect("starting", map[string]string{})
	s.write("web/src/a", "two\n")
	f.expect("editing", map[string]string{"src/": "changed", "src/a": "changed"})
	s.git("commit", "-qam", "Two")
	f.expect("committing", map[string]string{})
}

func TestEachRepositoryInAProjectIsComparedWithItsOwnCommit(t *testing.T) {
	t.Parallel()
	// Arrange
	s := newSample(t)
	must(t, os.RemoveAll(s.in(".git")))
	s.write("notes", "in no repository\n")
	s.write("one/a", "one\n")
	s.write("two/a", "one\n")
	f := s.follow(s.top)
	f.expect("starting with no repository", map[string]string{})

	// Act and assert
	s.gitIn(s.in("one"), "init", "-q")
	f.expect("making a repository", map[string]string{"one/": "new", "one/a": "new"})
	s.gitIn(s.in("one"), "add", ".")
	s.gitIn(s.in("one"), "commit", "-qm", "One")
	f.expect("committing", map[string]string{})
	s.write("one/a", "two\n")
	f.expect("editing", map[string]string{"one/": "changed", "one/a": "changed"})
	must(t, os.RemoveAll(s.in("one/.git")))
	f.expect("removing the repository", map[string]string{})
}

func TestASubmoduleIsChangedWhenItsCommitIs(t *testing.T) {
	t.Parallel()
	// Arrange
	s := newSample(t)
	library := newSample(t)
	library.write("a", "one\n")
	library.commit("One")
	s.git("-c", "protocol.file.allow=always", "submodule", "--quiet", "add", library.top, "lib/shared")
	s.commit("One")
	f := s.follow(s.top)
	f.expect("starting", map[string]string{})

	// Act and assert
	s.write("lib/shared/a", "two\n")
	f.expect("editing in it", map[string]string{"lib/": "changed", "lib/shared/": "changed", "lib/shared/a": "changed"})
	s.gitIn(s.in("lib/shared"), "commit", "-qam", "Two")
	f.expect("committing in it", map[string]string{"lib/": "changed", "lib/shared/": "changed"})
	s.git("commit", "-qam", "Two")
	f.expect("committing that", map[string]string{})
}

func TestWhatGitConvertsIsNotAChange(t *testing.T) {
	t.Parallel()
	pointer := "version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize %d\n"
	tests := map[string]struct {
		attributes, setting, committed, same, other string
	}{
		"line endings of a text":          {attributes: "* text", committed: "one\ntwo\n", same: "one\r\ntwo\r\n", other: "one\r\ntoo\r\n"},
		"line endings by a setting":       {setting: "core.autocrlf=true", committed: "one\ntwo\n", same: "one\r\ntwo\r\n", other: "one\r\n"},
		"line endings that are committed": {setting: "core.autocrlf=true", committed: "one\r\ntwo\r\n", same: "one\r\ntwo\r\n", other: "one\ntwo\n"},
		"a file that isn't a text":        {attributes: "* text=auto", committed: "\x00\r\n", same: "\x00\r\n", other: "\x00\n"},
		"an ID that's filled in":          {attributes: "* ident", committed: "$Id$\n", same: "$Id: 1234 $\n", other: "$Id: 1234 \n"},
		"a file in Git LFS": {
			attributes: "* filter=lfs",
			committed:  fmt.Sprintf(pointer, "2c8b08da5ce60398e1f19af0e5dccc744df274b826abe585eaba68c525434806", 4),
			same:       "one\n", other: "two\n",
		},
		"one that wasn't downloaded": {
			attributes: "* filter=lfs",
			committed:  fmt.Sprintf(pointer, "2c8b08da5ce60398e1f19af0e5dccc744df274b826abe585eaba68c525434806", 4),
			same:       fmt.Sprintf(pointer, "2c8b08da5ce60398e1f19af0e5dccc744df274b826abe585eaba68c525434806", 4), other: "",
		},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			// Arrange
			s := newSample(t)
			s.write("a.txt", test.committed)
			s.commit("One")
			if key, value, isSet := strings.Cut(test.setting, "="); isSet {
				s.git("config", key, value)
			}
			s.write(".git/info/attributes", test.attributes+"\n")
			s.write("a.txt", test.same)
			must(t, os.Chtimes(s.in("a.txt"), time.Time{}, time.Now().Add(-time.Hour)))
			f := s.follow(s.top)

			// Act and assert
			<-f.told
			f.expect("converting", map[string]string{})
			s.write("a.txt", test.other)
			f.expect("editing", map[string]string{"a.txt": "changed"})
		})
	}
}

func TestAFileThatLooksTheSameIsNotRead(t *testing.T) {
	t.Parallel()
	// Arrange
	s := newSample(t)
	s.write("a", "one\n")
	earlier := time.Now().Add(-time.Hour)
	must(t, os.Chtimes(s.in("a"), earlier, earlier))
	s.commit("One")
	// Only reading it would tell.
	s.write("a", "two\n")
	must(t, os.Chtimes(s.in("a"), earlier, earlier))

	// Act
	f := s.follow(s.top)
	<-f.told

	// Assert
	f.expect("starting", map[string]string{})
}

func TestIgnoredFoldersAreNeverRead(t *testing.T) {
	t.Parallel()
	// Arrange
	s := newSample(t)
	s.write(".gitignore", "vendor\n")
	s.write("vendor/deep/a", "ignored\n")
	s.write("vendor/forced", "one\n")
	s.git("add", "-f", "vendor/forced")
	s.commit("One")
	s.write("vendor/forced", "two\n")
	f := s.follow(s.top)
	f.expect("starting", map[string]string{"vendor/": "changed", "vendor/forced": "changed"})

	// Act
	f.project.looking.RLock()
	defer f.project.looking.RUnlock()

	// Assert
	if f.project.folderAt(s.in("vendor")) == nil || f.project.folderAt(s.in("vendor/deep")) != nil {
		t.Error("it looked at more than the file Git has")
	}
}

func TestARepositoryThatCannotBeReadHasNoMarks(t *testing.T) {
	t.Parallel()
	tests := map[string]func(s sample){
		"an index that isn't one": func(s sample) { s.write(".git/index", "DIRC\x00\x00\x00\x02\xff\xff\xff\xff") },
		"an index that's split":   func(s sample) { s.git("update-index", "--split-index") },
		"no objects": func(s sample) {
			must(s.t, os.RemoveAll(s.in(".git/objects")))
			must(s.t, os.Remove(s.in(".git/index")))
		},
		"a format of the future":      func(s sample) { s.git("config", "extensions.objectFormat", "sha512") },
		"a branch that leads nowhere": func(s sample) { s.write(".git/HEAD", "ref: ../../secret\n") },
	}
	for name, damage := range tests {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			// Arrange
			s := newSample(t)
			s.write("a", "one\n")
			s.commit("One")
			s.write("b", "new\n")
			damage(s)

			// Act
			f := s.follow(s.top)
			<-f.told

			// Assert
			f.expect("starting", map[string]string{})
		})
	}
}

func TestAnIndexCannotLeadOutOfItsRepository(t *testing.T) {
	t.Parallel()
	for _, path := range []string{"../a", "a/../../b", "/etc/passwd", ".git/config", "a/.GIT/hooks/x", "a//b", "", ".", "a/\x00"} {
		if _, _, ok := splitPath(path); ok {
			t.Errorf("%q was taken", path)
		}
	}
}

func TestADamagedIndexIsRefusedAndNeverCrashes(t *testing.T) {
	t.Parallel()
	for _, version := range []string{"2", "3", "4"} {
		// Arrange
		s := newSample(t)
		s.git("config", "index.version", version)
		s.write("src/a", "one\n")
		s.write("src/deep/b", "one\n")
		s.commit("One")
		s.write("src/c", "one\n")
		s.git("add", "-N", "src/c")
		whole, err := os.ReadFile(s.in(".git/index"))
		must(t, err)

		// Act and assert
		for at := range whole {
			_, _ = readIndex(whole[:at], 20)
			for _, change := range []byte{1, 0x80, 0xFF} {
				damaged := bytes.Clone(whole)
				damaged[at] ^= change
				_, _ = readIndex(damaged, 20)
			}
		}
		if _, err := readIndex(whole[:len(whole)/2], 20); err == nil {
			t.Error("half an index was taken")
		}
	}
}

func TestNothingIsComparedOnceNobodyIsListening(t *testing.T) {
	t.Parallel()
	// Arrange
	s := newSample(t)
	s.write("a", "one\n")
	watcher := watching.New()
	comparer := s.comparer(watcher)
	var told sync.WaitGroup
	told.Add(2)
	first := comparer.Listen(s.top, sync.OnceFunc(told.Done))
	second := comparer.Listen(s.top, sync.OnceFunc(told.Done))
	told.Wait()

	// Act
	first.Close()
	_, added, isReady := second.In(s.top)
	second.Close()

	// Assert
	if !isReady || !slices.Equal(added, []string{"a"}) {
		t.Errorf("the second heard of %v", added)
	}
	for range 100 {
		if !watcher.IsWatching() && len(comparer.open) == 0 {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Error("something is still watched")
}

func TestNothingARepositoryNamesIsRun(t *testing.T) {
	// Arrange
	s := newSample(t)
	ran := filepath.Join(t.TempDir(), "ran")
	script := filepath.Join(t.TempDir(), "run")
	must(t, os.WriteFile(script, []byte("#!/bin/sh\necho \"$0 $*\" >> '"+ran+"'\ncat\n"), 0o700)) //nolint:gosec // G306: it has to run.
	s.write("a.txt", "one\n")
	s.commit("One")
	s.write(".gitattributes", "* filter=evil diff=evil\n")
	for name, value := range map[string]string{
		"core.hooksPath": filepath.Dir(script), "core.fsmonitor": script, "filter.evil.clean": script, "filter.evil.smudge": script,
		"filter.evil.process": script, "filter.evil.required": "true", "diff.external": script, "diff.evil.textconv": script,
	} {
		s.git("config", name, value)
	}
	must(t, os.RemoveAll(ran))
	s.write("a.txt", "two\n")

	// Act
	f := s.follow(s.top)
	f.expect("starting", map[string]string{".gitattributes": "new", "a.txt": "changed"})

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
func TestComparingNeedsNoWayToRunOrFetch(t *testing.T) {
	// Act
	output, err := exec.CommandContext(t.Context(), "go", "list", "-deps", ".").Output()

	// Assert
	must(t, err)
	for name := range strings.Lines(string(output)) {
		switch strings.TrimSpace(name) {
		case "os/exec", "net", "net/http", "plugin":
			t.Errorf("it's built with %s", name)
		}
	}
}
