package textencoding

import (
	"math/rand/v2"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/rope"
)

func TestAFileIsWrittenBackAsItWasRead(t *testing.T) {
	files := map[string][]byte{
		UTF8:        []byte("caf\u00e9 \U0001F600\r\nx"),
		UTF8WithBOM: []byte("\xEF\xBB\xBFone\n"),
		UTF16LE:     {0xFF, 0xFE, 'a', 0, 0x3D, 0xD8, 0x00, 0xDE, 0, 0},
		UTF16BE:     {0xFE, 0xFF, 0, 'a', 0xD8, 0x3D, 0xDE, 0x00},
		Latin1:      {'c', 'a', 'f', 0xE9, 0x80, '\n'},
	}
	for want, data := range files {
		t.Run(want, func(t *testing.T) {
			// Act
			text, encoding, ok := DecodeBytes(data)
			written, _, fits := Encode(rope.New(text), encoding)
			again, isSame := DecodeBytesAs(data, encoding)

			// Assert
			if !ok || encoding != want || !fits || written.String() != string(data) {
				t.Errorf("%q was read as %s %q, and written as %q", data, encoding, text, written.String())
			}
			if !isSame || again != text {
				t.Errorf("read as %s, it's %q", encoding, again)
			}
		})
	}
}

func TestTextThatLatin1CannotHoldIsRefusedWithItsPlace(t *testing.T) {
	// Act
	_, offset, ok := Encode(rope.New("\u00e9\u20ac"), Latin1)

	// Assert
	if ok || offset != 2 {
		t.Errorf("got %d, %t", offset, ok)
	}
}

func TestBytesThatWouldNotComeBackTheSameAreRefused(t *testing.T) {
	tests := map[string][]byte{
		UTF8:        {0xE9},
		UTF8WithBOM: []byte("no mark"),
		UTF16LE:     {'a', 0},
		UTF16BE:     {0xFF, 0xFE, 'a', 0},
		Latin1:      {'a', 0},
	}
	for encoding, data := range tests {
		if text, ok := DecodeBytesAs(data, encoding); ok {
			t.Errorf("%q was read as %s, giving %q", data, encoding, text)
		}
	}
}

// A large file is held in pieces, and a character can lie across two of them.
func TestALargeFileIsReadAsASmallOneIs(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: only made-up texts come from it.
	letters := map[string][]string{
		UTF8: {"a", "\u00e9", "\u65e5", "\U0001F600", "\n"}, UTF8WithBOM: {"a", "\u65e5"},
		UTF16LE: {"a", "\U0001F600", "\x00"}, UTF16BE: {"\u65e5", "\U0001F600"}, Latin1: {"a", "\u00e9", "\u0080"},
	}
	for encoding, some := range letters {
		for range 20 {
			var text strings.Builder
			for range 60_000 {
				text.WriteString(some[random.IntN(len(some))])
			}
			if encoding == Latin1 {
				// Not UTF-8 by any chance.
				text.WriteString("\u00e9a")
			}

			data, _, fits := Encode(rope.New(text.String()), encoding)
			read, found, ok := Decode(rope.New(data.String()))

			if !fits || !ok || found != encoding || read.String() != text.String() {
				t.Fatalf("%s came back as %s, %v", encoding, found, ok)
			}
		}
	}
}
