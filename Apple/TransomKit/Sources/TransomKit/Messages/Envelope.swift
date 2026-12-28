import Foundation

/// Any message: a request, a response, or a notification.
public struct Envelope: Encodable, Equatable, Sendable {
    public var jsonrpc = "2.0"
    public var id: Int64?
    public var method: String?
    public var params: JSONValue?
    public var result: JSONValue?
    public var error: RunnerError?

    public var isRefused: Bool {
        error != nil
    }

    public init(
        id: Int64? = nil,
        method: String? = nil,
        params: JSONValue? = nil,
        result: JSONValue? = nil,
        error: RunnerError? = nil
    ) {
        self.id = id
        self.method = method
        self.params = params
        self.result = result
        self.error = error
    }

    /// Reads a message's body, refusing what §2 of the spec refuses.
    public init(body: Data) throws {
        guard case let .object(members) = try StrictJSONParser.parse(body) else {
            throw MalformedMessage()
        }
        jsonrpc = try Self.string(members["jsonrpc"]) ?? ""
        id = try Self.integer(members["id"])
        method = try Self.string(members["method"])
        params = members["params"]
        result = members["result"]
        error = try Self.error(members["error"])
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return try encoder.encode(self)
    }

    private static func string(_ value: JSONValue?) throws -> String? {
        switch value {
        case nil, .null: nil
        case let .string(text): text
        default: throw MalformedMessage()
        }
    }

    private static func integer(_ value: JSONValue?) throws -> Int64? {
        switch value {
        case nil, .null: nil
        case let .integer(number): number
        default: throw MalformedMessage()
        }
    }

    private static func error(_ value: JSONValue?) throws -> RunnerError? {
        switch value {
        case nil, .null:
            return nil
        case let .object(members):
            let code = try integer(members["code"]) ?? 0
            return RunnerError(
                code: ErrorCode(rawValue: Int(code)),
                message: try string(members["message"]) ?? "",
                data: members["data"]
            )
        default:
            throw MalformedMessage()
        }
    }
}
