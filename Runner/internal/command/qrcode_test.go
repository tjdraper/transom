package command

import (
	"strings"
	"testing"

	"rsc.io/qr"
)

func TestAQRCodeIsDrawnModuleByModule(t *testing.T) {
	// Arrange
	text := "transom-pair-1." + strings.Repeat("x", 300)
	code, err := qr.Encode(text, qr.L)
	if err != nil {
		t.Fatal(err)
	}

	// Act
	drawn := qrCode(text, 200, 100)

	// Assert
	lines := strings.Split(strings.TrimSuffix(drawn, "\n"), "\n")
	for y := -quietZone; y < code.Size+quietZone; y++ {
		line := lines[(y+quietZone)/2]
		line = strings.TrimSuffix(strings.TrimPrefix(line, blackOnWhite), ordinary)
		cells := []rune(line)
		if len(cells) != code.Size+2*quietZone {
			t.Fatalf("a line has %d cells", len(cells))
		}
		for x := -quietZone; x < code.Size+quietZone; x++ {
			dark := "█▀"
			if (y+quietZone)%2 == 1 {
				dark = "█▄"
			}
			if strings.ContainsRune(dark, cells[x+quietZone]) != code.Black(x, y) {
				t.Fatalf("the module at %d, %d is wrong", x, y)
			}
		}
	}
}

func TestAQRCodeIsLeftOutWhereItWouldNotFit(t *testing.T) {
	text := "transom-pair-1." + strings.Repeat("x", 300)
	if narrow := qrCode(text, 40, 100); strings.Contains(narrow, "█") || !strings.Contains(narrow, "columns") {
		t.Errorf("a narrow terminal got %q", narrow)
	}
	if short := qrCode(text, 200, 24); strings.Contains(short, "█") || !strings.Contains(short, "rows") {
		t.Errorf("a short terminal got %q", short)
	}
	if unseen := qrCode(text, 0, 0); unseen != "" {
		t.Errorf("what isn't a terminal got %q", unseen)
	}
}
