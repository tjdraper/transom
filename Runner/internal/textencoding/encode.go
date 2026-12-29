package textencoding

import (
	"bytes"
	"encoding/binary"
	"unicode/utf16"
	"unicode/utf8"
)

// IsKnown reports whether encoding is one of those the spec names.
func IsKnown(encoding string) bool {
	switch encoding {
	case UTF8, UTF8WithBOM, UTF16LE, UTF16BE, Latin1:
		return true
	default:
		return false
	}
}

// Encode gives the bytes of a file that holds text. When the encoding can't hold all of it, ok is
// false, and offset is where the first code point it can't hold starts.
func Encode(text, encoding string) (data []byte, offset int, ok bool) {
	switch encoding {
	case UTF8WithBOM:
		return append([]byte{0xEF, 0xBB, 0xBF}, text...), 0, true
	case UTF16LE:
		return encodeUTF16(text, binary.LittleEndian), 0, true
	case UTF16BE:
		return encodeUTF16(text, binary.BigEndian), 0, true
	case Latin1:
		data = make([]byte, 0, len(text))
		for i, r := range text {
			if r > 0xFF {
				return nil, i, false
			}
			data = append(data, byte(r)) //nolint:gosec // G115: it was just compared.
		}
		return data, 0, true
	default:
		return []byte(text), 0, true
	}
}

func encodeUTF16(text string, order binary.AppendByteOrder) []byte {
	units := utf16.Encode([]rune(text))
	data := order.AppendUint16(make([]byte, 0, 2*len(units)+2), 0xFEFF)
	for _, unit := range units {
		data = order.AppendUint16(data, unit)
	}
	return data
}

// DecodeAs reads the bytes as one encoding, and reports false when they aren't in it, or when writing
// the text back wouldn't give the same bytes.
func DecodeAs(data []byte, encoding string) (text string, ok bool) {
	switch encoding {
	case UTF8:
		text, ok = string(data), utf8.Valid(data)
	case UTF8WithBOM:
		rest, found := bytes.CutPrefix(data, []byte{0xEF, 0xBB, 0xBF})
		text, ok = string(rest), found && utf8.Valid(rest)
	case UTF16LE, UTF16BE:
		var found string
		text, found, ok = Decode(data)
		ok = ok && found == encoding
	case Latin1:
		text, ok = fromLatin1(data), true
	}
	if !ok || (encoding != UTF16LE && encoding != UTF16BE && bytes.IndexByte(data, 0) >= 0) {
		return "", false
	}
	return text, true
}

func fromLatin1(data []byte) string {
	runes := make([]rune, len(data))
	for i, b := range data {
		runes[i] = rune(b)
	}
	return string(runes)
}
