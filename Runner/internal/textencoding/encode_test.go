package textencoding

import (
	"bytes"
	"testing"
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
			text, encoding, ok := Decode(data)
			written, _, fits := Encode(text, encoding)
			again, isSame := DecodeAs(data, encoding)

			// Assert
			if !ok || encoding != want || !fits || !bytes.Equal(written, data) {
				t.Errorf("%q was read as %s %q, and written as %q", data, encoding, text, written)
			}
			if !isSame || again != text {
				t.Errorf("read as %s, it's %q", encoding, again)
			}
		})
	}
}

func TestTextThatLatin1CannotHoldIsRefusedWithItsPlace(t *testing.T) {
	// Act
	_, offset, ok := Encode("\u00e9\u20ac", Latin1)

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
		if text, ok := DecodeAs(data, encoding); ok {
			t.Errorf("%q was read as %s, giving %q", data, encoding, text)
		}
	}
}
