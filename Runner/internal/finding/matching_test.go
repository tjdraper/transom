package finding

import (
	"math/rand/v2"
	"slices"
	"strings"
	"testing"
	"unicode"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func searchFor(query string) *search {
	s := &search{root: "/shop", terms: termsOf(query), limit: 10, recent: map[string]int{}}
	s.mostAfter = make([]int, len(s.terms))
	return s
}

// marked puts what matched between brackets.
func marked(found protocol.FoundPath) string {
	var text strings.Builder
	at := 0
	for _, part := range found.Matched {
		text.WriteString(found.Path[at:part.Start] + "[" + found.Path[part.Start:part.End] + "]")
		at = int(part.End)
	}
	return text.String() + found.Path[at:]
}

func inFolder(paths ...string) []*folder {
	var folders []*folder
	for _, path := range paths {
		cut := strings.LastIndexByte(path, '/') + 1
		name := path[cut:]
		folders = append(folders, &folder{
			path: path[:cut], letters: lettersOf(path[:cut]), files: []file{{name: name, letters: lettersOf(name)}},
		})
	}
	return folders
}

func TestTheBestMatchComesFirst(t *testing.T) {
	tests := map[string]struct {
		query string
		paths []string
		want  []string
	}{
		"a name before a folder": {
			"cart", []string{"cart/index.php", "src/Cart.php"}, []string{"/shop/src/[Cart].php", "/shop/[cart]/index.php"},
		},
		"the whole name before a longer one": {
			"cart", []string{"src/CartItem.php", "src/deep/down/Cart.php"},
			[]string{"/shop/src/deep/down/[Cart].php", "/shop/src/[Cart]Item.php"},
		},
		"the starts of words before the middles": {
			"cc", []string{"src/accrue.php", "src/CartController.php"}, []string{"/shop/src/[C]art[C]ontroller.php", "/shop/src/a[cc]rue.php"},
		},
		"parts of the path": {
			"src/cart", []string{"lib/Cart.php", "src/models/Cart.php", "src/Cart.php"},
			[]string{"/shop/[src/Cart].php", "/shop/[src/]models/[Cart].php"},
		},
		"words in any order": {
			"php admin", []string{"admin/index.php", "admin/index.html", "web/index.php"}, []string{"/shop/[admin]/index.[php]"},
		},
		"letters outside ASCII": {
			"CAFÉ", []string{"menu/cafe.md", "menu/le café.md"}, []string{"/shop/menu/le [café].md"},
		},
		"not half of a letter outside ASCII": {"é", []string{"ã©.md", "naïve.md"}, nil},
		"nothing in the wrong order":         {"trac", []string{"cart.php"}, nil},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			s := searchFor(test.query)

			// Act
			found := s.run(t.Context(), inFolder(test.paths...))

			// Assert
			var got []string
			for _, one := range found {
				got = append(got, marked(s.describe(one)))
			}
			if strings.Join(got, "\n") != strings.Join(test.want, "\n") {
				t.Errorf("got\n%s\nwant\n%s", strings.Join(got, "\n"), strings.Join(test.want, "\n"))
			}
		})
	}
}

func TestMatchesHoldForAnyNames(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: the same names each time.
	texts := func(alphabet string, atMost int) string {
		letters := []rune(alphabet)
		made := make([]rune, 1+random.IntN(atMost))
		for i := range made {
			made[i] = letters[random.IntN(len(letters))]
		}
		return string(made)
	}
	var m matcher
	matches := 0
	for range 200_000 {
		// Arrange
		text := texts("abAB/.é1", 14)
		terms := termsOf(texts("abé/1", 5))
		one := &terms[0]

		// Act
		var places []int
		score, isMatch := m.score(one, []byte(text), &places)

		// Assert
		if !isMatch {
			continue
		}
		matches++
		if most := one.mostInPath(); score > most || (score > most-gapCosts && !isTogether(one, []byte(text))) {
			t.Fatalf("%q in %q scored %d, over the most it should", one.text, text, score)
		}
		spelled := make([]rune, 0, len(places))
		for i := len(places) - 1; i >= 0; i-- {
			if i < len(places)-1 && places[i] <= places[i+1] {
				t.Fatalf("%q in %q is out of order: %v", one.text, text, places)
			}
			r := []rune(text[places[i]:])[0]
			if r = unicode.ToLower(r); r >= 0x80 {
				r = one.codeOf(r, false)
			}
			spelled = append(spelled, r)
		}
		for i, r := range spelled {
			if r != rune(one.text[i]) {
				t.Fatalf("%q in %q matched other letters: %v", one.text, text, places)
			}
		}
		if len(spelled) != len(one.text) {
			t.Fatalf("%q in %q has %d places", one.text, text, len(spelled))
		}
	}
	if matches < 10_000 {
		t.Errorf("only %d matched, too few to tell", matches)
	}
}

func TestLeavingPathsOutChangesNothing(t *testing.T) {
	// Arrange
	random := rand.New(rand.NewPCG(3, 4)) //nolint:gosec // G404: the same.
	parts := []string{"src", "cart", "Cart", "controller", "index", "vendor", "a", "scart", "racart"}
	seen := map[string]bool{}
	var paths []string
	for len(paths) < 5000 {
		made := make([]string, 1+random.IntN(5))
		for i := range made {
			made[i] = parts[random.IntN(len(parts))]
		}
		path := strings.Join(made, "/") + parts[random.IntN(len(parts))] + ".php"
		if !seen[path] {
			seen[path] = true
			paths = append(paths, path)
		}
	}
	for _, query := range []string{"c", "cart", "src/c", "controller", "cart index", "rct", "src/cart/index"} {
		all := searchFor(query)
		all.limit = len(paths)
		few := searchFor(query)

		// Act
		everything := all.run(t.Context(), inFolder(paths...))
		best := few.run(t.Context(), inFolder(paths...))
		for range 20 {
			// Which worker finds what differs each time.
			again := searchFor(query)
			if next := again.run(t.Context(), inFolder(paths...)); !slices.Equal(next, best) {
				t.Errorf("%q: found %d and then %d others", query, len(best), len(next))
			}
		}

		// Assert
		for i := range best {
			if best[i] != everything[i] {
				t.Errorf("%q: number %d is %v, want %v", query, i, best[i], everything[i])
			}
		}
		if len(best) != few.limit {
			t.Errorf("%q: got %d", query, len(best))
		}
	}
}
