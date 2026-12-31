import Testing
@testable import Transom

struct ListeningAddressTests {
    @Test(arguments: [
        ("100.64.0.2", "100.64.0.2:4600"), (" 192.168.1.5:9000 ", "192.168.1.5:9000"),
        ("2001:db8::2", "[2001:db8::2]:4600"), ("[2001:db8::2]:9000", "[2001:db8::2]:9000"),
        ("0.0.0.0", "0.0.0.0:4600"), ("::", "[::]:4600"),
    ])
    func addressesGetTheirPort(_ typed: String, _ text: String) {
        #expect(ListeningAddress(typed)?.text == text)
    }

    @Test(arguments: [
        "", "desk.local", "100.64", "1", "100.64.0.2:", "100.64.0.2:0", "100.64.0.2:70000", "fe80::1%en0",
    ])
    func whatIsntAnAddressIsRefused(_ typed: String) {
        #expect(ListeningAddress(typed) == nil)
    }

    @Test func thisMacsOwnCanBeListenedOn() {
        for address in MacAddress.all() {
            #expect(ListeningAddress(address.address) != nil && !address.address.hasPrefix("127."))
        }
    }
}
