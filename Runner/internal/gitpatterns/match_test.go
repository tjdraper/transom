package gitpatterns

import (
	"math/rand/v2"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// Git itself says what each pattern should match, so odd ones can't be got wrong in the same way
// twice.
func TestPatternsMatchWhatGitMatches(t *testing.T) {
	patterns := []string{
		"vendor", "/vendor", "vendor/", "src/vendor", "*.log", "a*b", "a/*", "a/**", "**/b", "a/**/b", "**/b/**", "a**b",
		"***", "?", "a?c", "[ab]", "[!ab]", "[^ab]", "[a-c]", "[]a]", "[a-]", "[[:digit:]]", "[[:upper:]x]", "[a", "[[:nope:]]",
		`\*`, `\!a`, `a\ `, "a/b/", "/*", "/**", "*/b", "a/*/c", "**", "a/", "*a*a*b", "[a-c]*.txt", "b/c", "**/c/d", "A", "[[:a]",
	}
	paths := []string{
		"vendor", "src/vendor", "src/vendor/x", "x.log", "a/x.log", "ab", "axxb", "a/b", "a/x/b", "a/x/y/b", "b", "b/c", "a/b/c",
		"*", "!a", "a ", "abc", "a/c", "]", "-", "c", "5", "Q", "[a", "a.txt", "aaab", "x/c/d", "c/d", "a", "a-b", "[", "z/y/b/w",
	}
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: only made-up patterns come from it.
	for range 400 {
		patterns = append(patterns, made(random, `ab*?/[]!-^\`, 7))
	}
	for range 60 {
		paths = append(paths, strings.Trim(made(random, "ab/-]", 6), "/"))
	}
	paths = usable(paths)
	folder := t.TempDir()
	git(t, folder, "", "init", "-q")
	git(t, folder, "", "config", "core.ignorecase", "false")

	for _, text := range patterns {
		if strings.TrimLeft(text, "!") == "" || strings.HasPrefix(text, "!") || strings.HasSuffix(text, `\`) || strings.Trim(text, "/") == "" {
			continue
		}
		// Arrange
		if err := os.WriteFile(filepath.Join(folder, ".gitignore"), []byte(text+"\n"), 0o600); err != nil {
			t.Fatal(err)
		}
		pattern := Parse(text, false)

		// Act
		output := git(t, folder, strings.Join(paths, "\x00")+"\x00", "check-ignore", "--no-index", "--stdin", "-z")

		// Assert
		ignored := map[string]bool{}
		for path := range strings.SplitSeq(output, "\x00") {
			ignored[path] = true
		}
		for _, path := range paths {
			if got := matchesOrIsInside(pattern, path); got != ignored[path] {
				t.Errorf("%q matching %q: got %v, and Git %v", text, path, got, ignored[path])
			}
		}
	}
}

// matchesOrIsInside is what Git answers: it ignores everything in an ignored folder.
func matchesOrIsInside(pattern Pattern, path string) bool {
	for i := range len(path) {
		if path[i] == '/' && pattern.Matches(path[:i], true) {
			return true
		}
	}
	return pattern.Matches(path, false)
}

func made(random *rand.Rand, alphabet string, most int) string {
	text := make([]byte, 1+random.IntN(most))
	for i := range text {
		text[i] = alphabet[random.IntN(len(alphabet))]
	}
	return string(text)
}

func usable(paths []string) []string {
	var kept []string
	for _, path := range paths {
		if path != "" && !strings.Contains(path, "//") {
			kept = append(kept, path)
		}
	}
	return kept
}

func git(t *testing.T, folder, input string, arguments ...string) string {
	t.Helper()
	command := exec.CommandContext(t.Context(), "git", arguments...) //nolint:gosec // G204: the test's own arguments.
	command.Dir = folder
	command.Env = append(os.Environ(), "GIT_CONFIG_GLOBAL=/dev/null", "GIT_CONFIG_NOSYSTEM=1")
	command.Stdin = strings.NewReader(input)
	output, err := command.Output()
	// check-ignore exits with 1 when it finds nothing.
	if err != nil && command.ProcessState.ExitCode() != 1 {
		t.Fatalf("git %v: %v", arguments, err)
	}
	return string(output)
}

func TestIgnoringCase(t *testing.T) {
	if !Parse("Vendor", true).Matches("src/vENDOR", true) {
		t.Error("a literal name wasn't matched")
	}
	if !Parse("*.LOG", true).Matches("x.log", false) {
		t.Error("a pattern wasn't matched")
	}
	if Parse("Vendor", false).Matches("vendor", true) {
		t.Error("case was ignored where it counts")
	}
}

func TestAPatternMadeToBeSlowIsNot(t *testing.T) {
	// Arrange
	pattern := Parse(strings.Repeat("*a", 30)+"b", false)
	started := time.Now()

	// Act
	found := pattern.Matches(strings.Repeat("a", 200), false)

	// Assert
	if took := time.Since(started); found || took > time.Second {
		t.Errorf("got %v after %v", found, took)
	}
}
