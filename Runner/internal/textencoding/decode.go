// Package textencoding turns a file's bytes into the text Transom edits, and back.
package textencoding

import (
	"encoding/binary"
	"slices"
	"strings"
	"unicode/utf16"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/rope"
)

// The encodings, as §9 of the spec names them.
const (
	UTF8        = "utf-8"
	UTF8WithBOM = "utf-8-bom"
	UTF16LE     = "utf-16le"
	UTF16BE     = "utf-16be"
	Latin1      = "latin-1"
)

const (
	utf8Mark    = "\xEF\xBB\xBF"
	utf16LEMark = "\xFF\xFE"
	utf16BEMark = "\xFE\xFF"
)

// DecodeBytes is Decode, for a file that's small.
func DecodeBytes(data []byte) (text, encoding string, ok bool) {
	decoded, encoding, ok := Decode(rope.New(string(data)))
	return decoded.String(), encoding, ok
}

// Decode takes a byte order mark first, then UTF-8 if the bytes are valid, then Latin-1. It reports
// false when the bytes aren't text, or when writing the text back wouldn't give the same bytes.
func Decode(data rope.Rope) (text rope.Rope, encoding string, ok bool) {
	if rest, found := cutMark(data, utf16LEMark); found {
		text, ok = decodeUTF16(rest, binary.LittleEndian)
		return text, UTF16LE, ok
	}
	if rest, found := cutMark(data, utf16BEMark); found {
		text, ok = decodeUTF16(rest, binary.BigEndian)
		return text, UTF16BE, ok
	}
	if hasZero(data) {
		return rope.Rope{}, "", false
	}
	if rest, found := cutMark(data, utf8Mark); found && isValid(rest) {
		return rest, UTF8WithBOM, true
	}
	if isValid(data) {
		return data, UTF8, true
	}
	return fromLatin1(data), Latin1, true
}

func cutMark(data rope.Rope, mark string) (rest rope.Rope, found bool) {
	size := int64(len(mark))
	if data.Size() < size || data.Slice(0, size).String() != mark {
		return data, false
	}
	return data.Slice(size, data.Size()), true
}

func hasZero(data rope.Rope) bool {
	for chunk := range data.Chunks() {
		if strings.IndexByte(chunk, 0) >= 0 {
			return true
		}
	}
	return false
}

// isValid can go by chunks, since a rope cuts none inside a code point that's whole.
func isValid(data rope.Rope) bool {
	for chunk := range data.Chunks() {
		if !utf8.ValidString(chunk) {
			return false
		}
	}
	return true
}

func decodeUTF16(data rope.Rope, order binary.ByteOrder) (rope.Rope, bool) {
	if data.Size()%2 != 0 {
		return rope.Rope{}, false
	}
	var text rope.Builder
	var decoded []byte
	// What's left of the chunk before: half a unit, or a surrogate waiting for its partner.
	var left []byte
	for chunk := range data.Chunks() {
		units := slices.Concat(left, []byte(chunk))
		decoded = decoded[:0]
		for len(units) >= 2 {
			r := rune(order.Uint16(units))
			if !utf16.IsSurrogate(r) {
				decoded, units = utf8.AppendRune(decoded, r), units[2:]
				continue
			}
			if len(units) < 4 {
				break
			}
			// A surrogate with no partner would come back as a replacement character.
			if r = utf16.DecodeRune(r, rune(order.Uint16(units[2:]))); r == utf8.RuneError {
				return rope.Rope{}, false
			}
			decoded, units = utf8.AppendRune(decoded, r), units[4:]
		}
		text.Add(string(decoded))
		left = units
	}
	return text.Rope(), len(left) == 0
}

func fromLatin1(data rope.Rope) rope.Rope {
	var text rope.Builder
	var decoded []byte
	for chunk := range data.Chunks() {
		decoded = decoded[:0]
		for i := range len(chunk) {
			decoded = utf8.AppendRune(decoded, rune(chunk[i]))
		}
		text.Add(string(decoded))
	}
	return text.Rope()
}
