import Foundation
import Network

/// Where a runner can be reached.
public enum RunnerAddress {
    /// The socket of the runner on this computer, which §2 of the spec puts in the same place for everyone.
    public static var socketPath: String {
        URL.applicationSupportDirectory.appending(path: "Transom/Runner/runner.sock").path(percentEncoded: false)
    }

    /// Reads `host:port`, with an IPv6 host in brackets.
    static func endpoint(_ address: String) -> NWEndpoint? {
        let host: Substring
        let port: Substring
        if address.hasPrefix("[") {
            guard let close = address.lastIndex(of: "]"), address[close...].hasPrefix("]:") else {
                return nil
            }
            host = address[address.index(after: address.startIndex) ..< close]
            port = address[address.index(close, offsetBy: 2)...]
        } else {
            guard let colon = address.lastIndex(of: ":") else {
                return nil
            }
            host = address[..<colon]
            port = address[address.index(after: colon)...]
        }
        guard !host.isEmpty, let number = UInt16(port), number > 0, let port = NWEndpoint.Port(rawValue: number) else {
            return nil
        }
        return .hostPort(host: NWEndpoint.Host(String(host)), port: port)
    }
}
