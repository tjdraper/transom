package signingin

import (
	"net/netip"
	"testing"
)

func TestAnIPv6AddressCountsByItsBlock(t *testing.T) {
	tests := map[string]struct {
		one, other string
		isSame     bool
	}{
		"the same block":              {"2001:db8:0:1::1", "2001:db8:0:1:ffff::2", true},
		"another block":               {"2001:db8:0:1::1", "2001:db8:0:2::1", false},
		"IPv4 neighbors":              {"192.0.2.1", "192.0.2.2", false},
		"IPv4 written both ways":      {"192.0.2.1", "::ffff:192.0.2.1", true},
		"IPv4 neighbors, as IPv6":     {"::ffff:192.0.2.1", "::ffff:192.0.2.2", false},
		"the same, on two interfaces": {"fe80::1%en0", "fe80::1%en1", true},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			if got := Block(netip.MustParseAddr(test.one)) == Block(netip.MustParseAddr(test.other)); got != test.isSame {
				t.Errorf("counted together: %v", got)
			}
		})
	}
}
