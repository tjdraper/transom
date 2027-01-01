import Foundation
import Synchronization
@testable import TransomKit

/// A runner with one file, and what's on its disk, byte for byte. Any other path is a file with the same text
/// that's never saved.
nonisolated final class OneFileRunner: Sendable {
    static let path = "/shop/a.txt"

    struct Contents {
        var disk: String?
        var text: String
        var version: Int64 = 1
        var config: String
        var isUnsaved = false
        /// Whether the file's state says it's gone. Its text can be gone from the disk before anyone hears of that.
        var isKnownDeleted = false
        var isScratch = false
        var conflicts: [Conflict] = []
        var refusal: ErrorCode?
        var saves = 0
        var connection: Connection?
    }

    final class Connection: MessageTransport {
        let messages: AsyncThrowingStream<[Data], any Error>
        private let arriving: AsyncThrowingStream<[Data], any Error>.Continuation
        private let runner: OneFileRunner

        init(to runner: OneFileRunner) {
            self.runner = runner
            (messages, arriving) = AsyncThrowingStream.makeStream()
        }

        func send(_ message: Data) throws {
            for answer in try runner.answers(to: Envelope(body: message)) {
                try give(answer)
            }
        }

        func give(_ envelope: Envelope) throws {
            arriving.yield([try envelope.encoded()])
        }

        func raiseLimit() {
            // Nothing limits a message here.
        }

        func close() {
            arriving.finish()
        }
    }

    private let contents: Mutex<Contents>

    init(text: String, config: String) {
        contents = Mutex(Contents(disk: text, text: text, config: config))
    }

    func connect() -> Connection {
        let connection = Connection(to: self)
        contents.withLock { $0.connection = connection }
        return connection
    }

    var now: Contents {
        contents.withLock { $0 }
    }

    /// Changes something without telling the app.
    func change(_ change: @Sendable (inout Contents) -> Void) {
        contents.withLock { change(&$0) }
    }

    /// The same, and tells it.
    func tell(_ change: @Sendable (inout Contents) -> Void) throws {
        let (connection, message) = contents.withLock { contents in
            change(&contents)
            return (contents.connection, Self.changed(contents))
        }
        try connection?.give(message)
    }

    private static func changed(_ contents: Contents) -> Envelope {
        Envelope(method: "document/changed", params: .object([
            "documentId": .string("doc_1"), "from": .integer(contents.version), "version": .integer(contents.version),
            "changes": .array([]), "by": .object(["kind": .string("file")]), "state": state(contents),
        ]))
    }

    private static func state(_ contents: Contents, path: String = OneFileRunner.path) -> JSONValue {
        let file = contents.isScratch ? "scratch" : contents.isKnownDeleted ? "missing" : "present"
        return .object([
            "path": .string(path), "file": .string(file), "writable": .bool(true), "encoding": .string("utf-8"),
            "unsaved": .bool(contents.isUnsaved || contents.isScratch),
            "conflicts": (try? JSONValue(encoding: contents.conflicts)) ?? .null,
        ])
    }

    private func answers(to request: Envelope) throws -> [Envelope] {
        try contents.withLock { contents in
            let params = request.params ?? .null
            func answer(_ result: [String: JSONValue]) -> [Envelope] {
                [Envelope(id: request.id, result: .object(result))]
            }
            switch request.method {
            case "hello":
                return answer([
                    "protocol": .object(["version": .integer(1), "oldest": .integer(1)]),
                    "features": .array([]), "signedIn": .bool(true),
                    "runner": .object([
                        "name": .string("Desk"), "version": .string("1"), "platform": .string("linux"),
                    ]),
                ])
            case "document/open":
                return answer(try Self.open(params, contents))
            case "document/edit":
                let edit = try params.decode(as: DocumentEdit.self)
                if !edit.changes.isEmpty {
                    contents.text = try DocumentText(contents.text).applying(edit.changes).string
                    contents.version += 1
                    contents.isUnsaved = true
                }
                return answer(["version": .integer(contents.version), "state": Self.state(contents)])
            case "documents/save":
                return Self.save(try params.decode(as: DocumentSave.self), request.id, &contents)
            case "editorConfig/read":
                return answer(["files": .array([.object([
                    "path": .string("/shop/.editorconfig"), "text": .string(contents.config),
                ])])])
            case "cancel":
                return []
            default:
                return answer([:])
            }
        }
    }

    private static func open(_ params: JSONValue, _ contents: Contents) throws -> [String: JSONValue] {
        let asked = try params.decode(as: DocumentOpenRequest.self)
        guard asked.path == path else {
            var other = contents
            other.isUnsaved = false
            return [
                "documentId": .string("doc " + asked.path), "version": .integer(1), "text": .string("other\n"),
                "size": .integer(6), "lines": .integer(2), "state": state(other, path: asked.path),
            ]
        }
        var result: [String: JSONValue] = [
            "documentId": .string("doc_1"), "version": .integer(contents.version),
            "size": .integer(Int64(contents.text.utf8.count)),
            "lines": .integer(Int64(contents.text.utf8.count { $0 == UInt8(ascii: "\n") } + 1)),
            "state": state(contents),
        ]
        if let have = asked.have {
            result["from"] = .integer(have.version.rawValue)
            result["changes"] = .array([])
        } else {
            result["text"] = .string(contents.text)
        }
        return result
    }

    /// As §10 of the spec has it.
    private static func save(_ asked: DocumentSave, _ id: Int64?, _ contents: inout Contents) -> [Envelope] {
        contents.saves += 1
        var refusal = contents.refusal
        var told: [Envelope] = []
        let document = asked.documents[0]
        if contents.disk == nil, document.ifPresent == true {
            contents.isKnownDeleted = true
            told = [changed(contents)]
            refusal = .outOfDate
        } else if !contents.conflicts.isEmpty {
            refusal = .hasConflicts
        } else if document.version.rawValue != contents.version {
            refusal = .outOfDate
        }
        if refusal == nil {
            contents.disk = contents.text
            contents.isUnsaved = false
            contents.isKnownDeleted = false
        }
        let saved: [String: JSONValue] = refusal.map { code in
            ["error": .object(["code": .integer(Int64(code.rawValue)), "message": .string("No room.")])]
        } ?? ["state": state(contents)]
        return told + [Envelope(id: id, result: .object(["documents": .array([.object(saved)])]))]
    }
}
