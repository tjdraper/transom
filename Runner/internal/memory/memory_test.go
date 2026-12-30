package memory

import "testing"

func TestEnoughIsLeftForEverythingElse(t *testing.T) {
	const gib = 1 << 30
	for total, want := range map[int64]int64{gib / 2: gib / 8, gib: gib / 2, 4 * gib: 3 * gib, 16 * gib: 12 * gib, 64 * gib: 60 * gib} {
		if got := Room(total); got != want {
			t.Errorf("of %d bytes, files can take %d, not %d", total, got, want)
		}
	}
	if Total() < gib/4 {
		t.Errorf("this computer has %d bytes", Total())
	}
}
