// Package textencoding turns a file's bytes into the text Transom edits.
package textencoding

import (
	"bytes"
	"encoding/binary"
	"unicode/utf16"
	"unicode/utf8"
)

// The encodings, as §9 of the spec names them.
const (
	UTF8        = "utf-8"
	UTF8WithBOM = "utf-8-bom"
	UTF16LE     = "utf-16le"
	UTF16BE     = "utf-16be"
	Latin1      = "latin-1"
)

// Decode takes a byte order mark first, then UTF-8 if the bytes are valid, then Latin-1. It reports
// false when the bytes aren't text, or when writing the text back wouldn't give the same bytes.
func Decode(data []byte) (text, encoding string, ok bool) {
	if rest, found := bytes.CutPrefix(data, []byte{0xFF, 0xFE}); found {
		text, ok = decodeUTF16(rest, binary.LittleEndian)
		return text, UTF16LE, ok
	}
	if rest, found := bytes.CutPrefix(data, []byte{0xFE, 0xFF}); found {
		text, ok = decodeUTF16(rest, binary.BigEndian)
		return text, UTF16BE, ok
	}
	if bytes.IndexByte(data, 0) >= 0 {
		return "", "", false
	}
	if rest, found := bytes.CutPrefix(data, []byte{0xEF, 0xBB, 0xBF}); found && utf8.Valid(rest) {
		return string(rest), UTF8WithBOM, true
	}
	if utf8.Valid(data) {
		return string(data), UTF8, true
	}
	runes := make([]rune, len(data))
	for i, b := range data {
		runes[i] = rune(b)
	}
	return string(runes), Latin1, true
}

func decodeUTF16(data []byte, order binary.ByteOrder) (string, bool) {
	if len(data)%2 != 0 {
		return "", false
	}
	units := make([]uint16, len(data)/2)
	for i := range units {
		units[i] = order.Uint16(data[2*i:])
	}
	for i := 0; i < len(units); i++ {
		if !utf16.IsSurrogate(rune(units[i])) {
			continue
		}
		// A surrogate with no partner would come back as a replacement character.
		if i+1 >= len(units) || utf16.DecodeRune(rune(units[i]), rune(units[i+1])) == utf8.RuneError {
			return "", false
		}
		i++
	}
	return string(utf16.Decode(units)), true
}
