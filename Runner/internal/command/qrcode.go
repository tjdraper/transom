package command

import (
	"fmt"
	"strings"

	"rsc.io/qr"
)

// quietZone is how many empty modules are around a QR code. The standard asks for four, but scanners
// read one with two, and a terminal has few rows to spare.
const quietZone = 2

// blackOnWhite is there whatever the terminal's theme, since some scanners don't read a light code on
// a dark background.
const (
	blackOnWhite = "\x1b[38;5;16;48;5;231m"
	ordinary     = "\x1b[0m"
)

// qrCode draws text for a camera to read, or says how large the terminal has to be for that. It's
// empty where nobody could see it.
func qrCode(text string, columns, rows int) string {
	if columns <= 0 || rows <= 0 {
		return ""
	}
	// A screen isn't torn or stained, so the least error correction does, and keeps it small.
	code, err := qr.Encode(text, qr.L)
	if err != nil {
		return ""
	}
	side := code.Size + 2*quietZone
	// Two modules fit in a cell, and the shell or the text below takes a row or two.
	needed := (side+1)/2 + 2
	if columns < side || rows < needed {
		return fmt.Sprintf("To see a QR code to scan too, make this terminal at least %d columns by %d rows, and try again.\n", side, needed)
	}
	var drawn strings.Builder
	for y := -quietZone; y < code.Size+quietZone; y += 2 {
		drawn.WriteString(blackOnWhite)
		for x := -quietZone; x < code.Size+quietZone; x++ {
			switch above, below := code.Black(x, y), code.Black(x, y+1); {
			case above && below:
				drawn.WriteString("█")
			case above:
				drawn.WriteString("▀")
			case below:
				drawn.WriteString("▄")
			default:
				drawn.WriteString(" ")
			}
		}
		drawn.WriteString(ordinary + "\n")
	}
	return drawn.String()
}
