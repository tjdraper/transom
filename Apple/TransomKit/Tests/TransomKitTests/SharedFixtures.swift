import Foundation
import TransomKit

/// Reads the files in Protocol/fixtures, which every client's tests share.
enum SharedFixtures {
    static let root = URL(filePath: #filePath)
        .appending(path: "../../../../../Protocol/fixtures")
        .standardized

    static func table<Table: Decodable>(_ name: String, as type: Table.Type) throws -> Table {
        try JSONDecoder().decode(type, from: Data(contentsOf: root.appending(path: name)))
    }

    static func exchange(_ name: String) throws -> Exchange {
        try table("exchanges/\(name).json", as: Exchange.self)
    }

    /// The names of the exchanges a client can play, which leaves out what no proper client sends.
    static func clientExchangeNames() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "exchanges").path)
            .filter { $0.hasSuffix(".json") }
            .map { String($0.dropLast(".json".count)) }
            .filter { try !exchange($0).steps.contains { $0.malformed == true } }
            .sorted()
    }
}

/// One conversation, or several at once, with one runner.
struct Exchange: Decodable {
    struct Connection: Decodable {
        let transport: String
        let client: ClientInfo
        let interactive: Bool
        let deviceId: String?
        let keyHash: String?
    }

    let connections: [String: Connection]
    let steps: [ExchangeStep]
}

/// One thing that happens. Only one field besides `device` and `malformed` is set.
struct ExchangeStep: Decodable {
    struct Typing: Decodable {
        let documentId: String
        let changes: [Change]
    }

    struct Saving: Decodable {
        let documentIds: [String]
    }

    struct Resolving: Decodable {
        let documentId: String
        let conflictIds: [String]
        let changes: [Change]
    }

    struct Reverting: Decodable {
        let documentId: String
    }

    struct Scrolling: Decodable {
        let documentId: String
        let line: Int64
    }

    struct Showing: Decodable {
        let agreement: ProtocolAgreement?
        let documentId: String?
        let text: String?
        let unsaved: Bool?
        let conflicts: [String]?
    }

    private enum CodingKeys: String, CodingKey {
        case device = "on"
        case malformed, client, runner, types, saves, resolves, reverts, scrolls, drops, connects, relaunches, disk
        case losesData, shows
    }

    let device: String?
    let malformed: Bool?
    let client: JSONValue?
    let runner: JSONValue?
    let types: Typing?
    let saves: Saving?
    let resolves: Resolving?
    let reverts: Reverting?
    let scrolls: Scrolling?
    let drops: Bool?
    let connects: Bool?
    let relaunches: Bool?
    let disk: JSONValue?
    let losesData: Bool?
    let shows: Showing?
}
