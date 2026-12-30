package textencoding

import (
	"encoding/binary"
	"unicode/utf16"

	"github.com/tjdraper/transom/Runner/internal/rope"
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
func Encode(text rope.Rope, encoding string) (data rope.Rope, offset int64, ok bool) {
	switch encoding {
	case UTF8WithBOM:
		return rope.New(utf8Mark).Append(text), 0, true
	case UTF16LE:
		return rope.New(utf16LEMark).Append(encodeUTF16(text, binary.LittleEndian)), 0, true
	case UTF16BE:
		return rope.New(utf16BEMark).Append(encodeUTF16(text, binary.BigEndian)), 0, true
	case Latin1:
		return encodeLatin1(text)
	default:
		return text, 0, true
	}
}

func encodeUTF16(text rope.Rope, order binary.AppendByteOrder) rope.Rope {
	var data rope.Builder
	var units []uint16
	var encoded []byte
	for chunk := range text.Chunks() {
		units, encoded = units[:0], encoded[:0]
		for _, r := range chunk {
			units = utf16.AppendRune(units, r)
		}
		for _, unit := range units {
			encoded = order.AppendUint16(encoded, unit)
		}
		data.Add(string(encoded))
	}
	return data.Rope()
}

func encodeLatin1(text rope.Rope) (data rope.Rope, offset int64, ok bool) {
	var built rope.Builder
	var encoded []byte
	for chunk := range text.Chunks() {
		encoded = encoded[:0]
		for i, r := range chunk {
			if r > 0xFF {
				return rope.Rope{}, offset + int64(i), false
			}
			encoded = append(encoded, byte(r)) //nolint:gosec // G115: it was just compared.
		}
		built.Add(string(encoded))
		offset += int64(len(chunk))
	}
	return built.Rope(), 0, true
}

// DecodeBytesAs is DecodeAs, for a file that's small.
func DecodeBytesAs(data []byte, encoding string) (text string, ok bool) {
	decoded, ok := DecodeAs(rope.New(string(data)), encoding)
	return decoded.String(), ok
}

// DecodeAs reads the bytes as one encoding, and reports false when they aren't in it, or when writing
// the text back wouldn't give the same bytes.
func DecodeAs(data rope.Rope, encoding string) (text rope.Rope, ok bool) {
	switch encoding {
	case UTF8:
		text, ok = data, isValid(data)
	case UTF8WithBOM:
		text, ok = cutMark(data, utf8Mark)
		ok = ok && isValid(text)
	case UTF16LE, UTF16BE:
		var found string
		text, found, ok = Decode(data)
		ok = ok && found == encoding
	case Latin1:
		text, ok = fromLatin1(data), true
	}
	if !ok || (encoding != UTF16LE && encoding != UTF16BE && hasZero(data)) {
		return rope.Rope{}, false
	}
	return text, true
}
