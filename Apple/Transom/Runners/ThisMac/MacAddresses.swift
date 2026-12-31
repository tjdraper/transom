#if os(macOS)
import Foundation
import Network
import SystemConfiguration

/// An address this Mac has that another device could reach.
struct MacAddress: Identifiable, Equatable {
    let address: String
    /// What the network is called, such as Wi-Fi.
    let network: String

    var id: String {
        address
    }

    static func all() -> [MacAddress] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else {
            return []
        }
        defer { freeifaddrs(first) }
        let names = networkNames()
        return sequence(first: first, next: { $0?.pointee.ifa_next }).compactMap(\.self).compactMap { interface in
            guard let socket = interface.pointee.ifa_addr, let text = text(of: socket), isReachable(text) else {
                return nil
            }
            let name = String(cString: interface.pointee.ifa_name)
            return MacAddress(address: text, network: names[name] ?? (isTunnel(name) ? "VPN" : name))
        }
    }

    private static func text(of socket: UnsafeMutablePointer<sockaddr>) -> String? {
        guard [AF_INET, AF_INET6].contains(Int32(socket.pointee.sa_family)) else {
            return nil
        }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let length = socklen_t(socket.pointee.sa_len)
        guard getnameinfo(socket, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else {
            return nil
        }
        return String(bytes: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), encoding: .utf8)
    }

    /// Not one that only works on this Mac, or only on one network cable.
    private static func isReachable(_ text: String) -> Bool {
        if let address = IPv4Address(text) {
            return !address.isLoopback && !address.isLinkLocal
        }
        return IPv6Address(text).map { !$0.isLoopback && !$0.isLinkLocal } ?? false
    }

    private static func isTunnel(_ name: String) -> Bool {
        ["utun", "ipsec", "ppp", "wg"].contains { name.hasPrefix($0) }
    }

    private static func networkNames() -> [String: String] {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        return interfaces.reduce(into: [:]) { names, interface in
            if let name = SCNetworkInterfaceGetBSDName(interface) {
                names[name as String] = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?
            }
        }
    }
}

/// An address and port as the runner takes them, such as `100.64.0.2:4600` or `[2001:db8::2]:4600`.
struct ListeningAddress: Equatable {
    static let ordinaryPort = 4600

    let text: String

    /// Nil when it isn't an IP address, with or without a port. The port given is for one without.
    init?(_ typed: String, port: Int = ordinaryPort) {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        guard (1 ... 65535).contains(port), !typed.contains("%") else {
            return nil
        }
        if IPv4Address(typed) != nil, typed.split(separator: ".").count == 4 {
            text = "\(typed):\(port)"
        } else if IPv6Address(typed) != nil {
            text = "[\(typed)]:\(port)"
        } else if let colon = typed.lastIndex(of: ":"), let own = Int(typed[typed.index(after: colon)...]),
                  let whole = Self(Self.withoutBrackets(typed[..<colon]), port: own) {
            text = whole.text
        } else {
            return nil
        }
    }

    private static func withoutBrackets(_ host: Substring) -> String {
        host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : String(host)
    }
}
#endif
