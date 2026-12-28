package ignoring

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/repositories"
)

func write(t *testing.T, path, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
}

func git(t *testing.T, home, folder, input string, arguments ...string) string {
	t.Helper()
	command := exec.CommandContext(t.Context(), "git", arguments...) //nolint:gosec // G204: the test's own arguments.
	command.Dir = folder
	command.Env = []string{"HOME=" + home, "PATH=" + os.Getenv("PATH"), "GIT_CONFIG_NOSYSTEM=1"}
	command.Stdin = strings.NewReader(input)
	output, err := command.Output()
	// check-ignore exits with 1 when it finds nothing.
	if err != nil && command.ProcessState.ExitCode() != 1 {
		t.Fatalf("git %v: %v", arguments, err)
	}
	return string(output)
}

func finder(home string, projects ...string) *Finder {
	return &Finder{User: repositories.NewUser(access.New(home)), Projects: func() []string { return projects }}
}

func ignores(finder *Finder, path string, isFolder bool) bool {
	return finder.For(filepath.Dir(path)).Ignores(filepath.Base(path), isFolder)
}

func TestTheRulesOfEveryLevelAreGits(t *testing.T) {
	// Arrange
	home, top := t.TempDir(), t.TempDir()
	git(t, home, top, "", "init", "-q")
	write(t, filepath.Join(home, ".gitconfig"), "[include]\n\tpath = more\n[core]\n\texcludesFile = ~/unused\n")
	write(t, filepath.Join(home, "more"), "[core]\n\texcludesFile = /nowhere\n")
	write(t, filepath.Join(home, "unused"), "*.swp\nmine\n")
	write(t, filepath.Join(top, ".git/info/exclude"), "secret\n!mine\n")
	write(t, filepath.Join(top, ".gitignore"),
		"\xEF\xBB\xBFvendor/\r\n# a comment\n\\#not\n*.log\n!keep.log\n/only-top\nspaced   \nkept\\ \n\n!\n/\na/**/deep\nout/*\n!out/in\n")
	write(t, filepath.Join(top, "src/.gitignore"), "!*.log\n/built\nnested/x\n")
	write(t, filepath.Join(top, "src/more/.gitignore"), "*.log\n")
	files := []string{
		"vendor/a", "vendor/b/c", "src/vendor/a", "# a comment", "#not", "x.log", "keep.log", "src/x.log", "src/more/x.log",
		"only-top", "src/only-top", "spaced", "kept ", "kept", "a/deep", "a/b/deep", "a/b/c/deep", "out/x", "out/in", "src/built",
		"src/more/built", "src/nested/x", "nested/x", "x.swp", "secret", "mine", "src/secret", "index.php",
	}
	for _, file := range files {
		write(t, filepath.Join(top, file), "")
	}
	rules := finder(home)

	// Act
	output := git(t, home, top, strings.Join(files, "\x00")+"\x00", "check-ignore", "--no-index", "--stdin", "-z")

	// Assert
	ignored := map[string]bool{}
	for file := range strings.SplitSeq(output, "\x00") {
		ignored[file] = true
	}
	if len(ignored) < 10 {
		t.Fatalf("Git ignored only %v", ignored)
	}
	for _, file := range files {
		if got := ignores(rules, filepath.Join(top, file), false); got != ignored[file] {
			t.Errorf("%q: got %v, and Git %v", file, got, ignored[file])
		}
	}
}

func TestCaseCountsUnlessTheRepositorySaysOtherwise(t *testing.T) {
	for setting, want := range map[string]bool{"true": true, "false": false} {
		// Arrange
		home, top := t.TempDir(), t.TempDir()
		git(t, home, top, "", "init", "-q")
		git(t, home, top, "", "config", "core.ignorecase", setting)
		write(t, filepath.Join(top, ".gitignore"), "Vendor\n")

		// Act
		got := ignores(finder(home), filepath.Join(top, "vendor"), true)

		// Assert
		if got != want {
			t.Errorf("with core.ignorecase %s, got %v", setting, got)
		}
	}
}

func TestARepositoryInAnotherHasItsOwnRules(t *testing.T) {
	// Arrange
	home, top := t.TempDir(), t.TempDir()
	git(t, home, top, "", "init", "-q")
	write(t, filepath.Join(top, ".gitignore"), "*.log\n/vendor\n")
	for _, inside := range []string{"tools", "vendor/package"} {
		write(t, filepath.Join(top, inside, "x.log"), "")
		git(t, home, filepath.Join(top, inside), "", "init", "-q")
	}
	rules := finder(home)

	// Act
	own := ignores(rules, filepath.Join(top, "tools/x.log"), false)
	inIgnored := ignores(rules, filepath.Join(top, "vendor/package/x.php"), false)

	// Assert
	if own {
		t.Error("the outer repository's rules reached into the inner one")
	}
	if !inIgnored {
		t.Error("a repository in an ignored folder isn't ignored")
	}
}

func TestAWorktreeSharesTheRepositorysExcludes(t *testing.T) {
	// Arrange
	home, top := t.TempDir(), t.TempDir()
	main, worktree := filepath.Join(top, "main"), filepath.Join(top, "worktree")
	write(t, filepath.Join(main, "a"), "")
	git(t, home, main, "", "init", "-q")
	git(t, home, main, "", "add", ".")
	git(t, home, main, "", "-c", "user.name=Sam", "-c", "user.email=sam@example.com", "commit", "-qm", "One")
	git(t, home, main, "", "worktree", "add", "-q", worktree)
	write(t, filepath.Join(main, ".git/info/exclude"), "secret\n")

	// Act
	got := ignores(finder(home), filepath.Join(worktree, "secret"), false)

	// Assert
	if !got {
		t.Error("it isn't ignored")
	}
}

func TestWithoutARepositoryOnlyAProjectsRulesCount(t *testing.T) {
	// Arrange
	top := t.TempDir()
	write(t, filepath.Join(top, ".gitignore"), "*\n")
	write(t, filepath.Join(top, "shop/.gitignore"), "vendor\n")

	// Act
	inProject := ignores(finder(t.TempDir(), filepath.Join(top, "shop")), filepath.Join(top, "shop/src/vendor"), true)
	above := ignores(finder(t.TempDir(), filepath.Join(top, "shop")), filepath.Join(top, "shop/src"), true)
	elsewhere := ignores(finder(t.TempDir()), filepath.Join(top, "shop/src/vendor"), true)

	// Assert
	if !inProject || above || elsewhere {
		t.Errorf("got %v in the project, %v from above it, and %v with no project", inProject, above, elsewhere)
	}
}

func TestAGitignoreThatIsNotAnOrdinaryFileIsLeftAlone(t *testing.T) {
	// Arrange
	home, top := t.TempDir(), t.TempDir()
	git(t, home, top, "", "init", "-q")
	write(t, filepath.Join(top, "patterns"), "vendor\n")
	if err := os.Symlink("patterns", filepath.Join(top, ".gitignore")); err != nil {
		t.Fatal(err)
	}
	makePipe(t, filepath.Join(top, "src"), ".gitignore")

	// Act
	linked := ignores(finder(home), filepath.Join(top, "vendor"), true)
	piped := ignores(finder(home), filepath.Join(top, "src/vendor"), true)

	// Assert
	if linked || piped {
		t.Errorf("got %v from a symlink, and %v from a pipe", linked, piped)
	}
}

func makePipe(t *testing.T, folder, name string) {
	t.Helper()
	if err := os.MkdirAll(folder, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := syscall.Mkfifo(filepath.Join(folder, name), 0o600); err != nil {
		t.Fatal(err)
	}
}
