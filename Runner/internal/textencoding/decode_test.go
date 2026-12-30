package textencoding

import "testing"

func TestDecode(t *testing.T) {
	tests := map[string]struct {
		data, text, encoding string
		ok                   bool
	}{
		"nothing":                        {"", "", UTF8, true},
		"UTF-8":                          {"caf\u00e9\r\n", "caf\u00e9\r\n", UTF8, true},
		"UTF-8 with a mark":              {"\xEF\xBB\xBFone", "one", UTF8WithBOM, true},
		"UTF-16, little end first":       {"\xFF\xFEo\x00\x3D\xD8\x00\xDE", "o\U0001F600", UTF16LE, true},
		"UTF-16, big end first":          {"\xFE\xFF\x00o\xD8\x3D\xDE\x00", "o\U0001F600", UTF16BE, true},
		"Latin-1":                        {"caf\xE9", "caf\u00e9", Latin1, true},
		"a mark, then not UTF-8":         {"\xEF\xBB\xBF\xE9", "\u00ef\u00bb\u00bf\u00e9", Latin1, true},
		"a zero byte":                    {"one\x00", "", "", false},
		"half a UTF-16 unit":             {"\xFF\xFEo", "", UTF16LE, false},
		"a surrogate with no partner":    {"\xFF\xFE\x3D\xD8", "", UTF16LE, false},
		"a surrogate before a letter":    {"\xFF\xFE\x3D\xD8o\x00", "", UTF16LE, false},
		"the second surrogate by itself": {"\xFF\xFE\x00\xDEo\x00", "", UTF16LE, false},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			text, encoding, ok := DecodeBytes([]byte(test.data))

			// Assert
			if text != test.text || encoding != test.encoding || ok != test.ok {
				t.Errorf("got %q, %q, %v", text, encoding, ok)
			}
		})
	}
}
