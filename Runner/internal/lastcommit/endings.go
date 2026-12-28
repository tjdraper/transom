package lastcommit

import (
	"bytes"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/repositories"
)

// withEndings gives a committed file the line endings Git would check it out with. It follows Git's
// convert.c.
func withEndings(data []byte, attributes attributes, settings repositories.Settings) []byte {
	text, eol := attributes.values["text"], attributes.values["eol"]
	if text == unspecified {
		// What the attribute was called before Git 1.7.2.
		if text = attributes.values["crlf"]; text == "input" {
			text, eol = set, "lf"
		}
	}
	if text == unset || (text == unspecified && eol != "lf" && eol != "crlf" && !strings.EqualFold(settings.Value("core", "autocrlf"), "input") && !settings.IsTrue("core", "autocrlf")) {
		return data
	}
	isAuto := text == "auto" || (text == unspecified && eol != "lf" && eol != "crlf")
	if !endsWithCRLF(eol, settings) {
		return data
	}
	found := count(data)
	if found.lf == 0 || (isAuto && (found.cr > 0 || found.crlf > 0 || found.isBinary())) {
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
