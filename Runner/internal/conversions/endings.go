package conversions

import (
	"bytes"
	"regexp"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/repositories"
)

// endings is what Git does to a file's line endings.
type endings int

const (
	untouched endings = iota
	// asText is for every line ending, and ifText only for those of a file that looks like text.
	asText
	ifText
)

// endings follows Git's convert.c. eol is what the attributes say of it, if anything.
func (a Attributes) endings() (kind endings, eol string) {
	text, eol := a.values["text"], a.values["eol"]
	if text == unspecified {
		// What the attribute was called before Git 1.7.2.
		if text = a.values["crlf"]; text == "input" {
			text, eol = set, "lf"
		}
	}
	hasEOL := eol == "lf" || eol == "crlf"
	isAutomatic := a.settings.IsTrue("core", "autocrlf") || strings.EqualFold(a.settings.Value("core", "autocrlf"), "input")
	switch {
	case text == unset, text == unspecified && !hasEOL && !isAutomatic:
		return untouched, eol
	case text == "auto", text == unspecified && !hasEOL:
		return ifText, eol
	default:
		return asText, eol
	}
}

// CheckedOut gives a committed file the line endings Git would check it out with.
func (a Attributes) CheckedOut(data []byte) []byte {
	kind, eol := a.endings()
	if kind == untouched || !endsWithCRLF(eol, a.settings) {
		return data
	}
	found := count(data)
	if found.lf == 0 || (kind == ifText && (found.cr > 0 || found.crlf > 0 || found.isBinary())) {
		return data
	}
	converted := make([]byte, 0, len(data)+found.lf)
	for line := range bytes.Lines(data) {
		if body, ended := bytes.CutSuffix(line, []byte("\n")); ended && !bytes.HasSuffix(body, []byte("\r")) {
			converted = append(append(converted, body...), "\r\n"...)
		} else {
			converted = append(converted, line...)
		}
	}
	return converted
}

// filledIn is an $Id$ that Git has filled in.
var filledIn = regexp.MustCompile(`\$Id:[^$\n]*\$`)

// IsConverted reports whether Git might keep the file's bytes as others than it's checked out with,
// apart from a filter or an encoding.
func (a Attributes) IsConverted() bool {
	kind, _ := a.endings()
	return kind != untouched || a.HasID()
}

// TakenIn gives a file the bytes Git would keep for it. kept reads what Git has of it now.
func (a Attributes) TakenIn(data []byte, kept func() []byte) []byte {
	kind, _ := a.endings()
	if kind != untouched && bytes.Contains(data, []byte("\r\n")) && (kind == asText || (!count(data).isBinary() && !hasCRLF(kept()))) {
		data = bytes.ReplaceAll(data, []byte("\r\n"), []byte("\n"))
	}
	if a.HasID() {
		data = filledIn.ReplaceAllLiteral(data, []byte("$Id$"))
	}
	return data
}

// hasCRLF is for a file that Git already has with those line endings, which it then leaves alone.
func hasCRLF(kept []byte) bool {
	found := count(kept)
	return found.crlf > 0 && !found.isBinary()
}

func endsWithCRLF(eol string, settings repositories.Settings) bool {
	switch {
	case eol == "crlf":
		return true
	case eol == "lf":
		return false
	case settings.IsTrue("core", "autocrlf"):
		return true
	case strings.EqualFold(settings.Value("core", "autocrlf"), "input"):
		return false
	default:
		return strings.EqualFold(settings.Value("core", "eol"), "crlf")
	}
}

type counts struct {
	// cr and lf are the ones that aren't in a crlf.
	cr, lf, crlf         int
	zero                 int
	printable, unprinted int
}

func count(data []byte) counts {
	var found counts
	for i := 0; i < len(data); i++ {
		switch b := data[i]; {
		case b == '\r' && i+1 < len(data) && data[i+1] == '\n':
			found.crlf++
			i++
		case b == '\r':
			found.cr++
		case b == '\n':
			found.lf++
		case b == 0:
			found.zero++
			found.unprinted++
		case b == '\b' || b == '\t' || b == '\x1b' || b == '\f':
			found.printable++
		case b < ' ' || b == 0x7F:
			found.unprinted++
		default:
			found.printable++
		}
	}
	// One at the very end is how DOS ended a file.
	if len(data) > 0 && data[len(data)-1] == 0x1A {
		found.unprinted--
	}
	return found
}

func (c counts) isBinary() bool {
	return c.cr > 0 || c.zero > 0 || c.printable>>7 < c.unprinted
}
