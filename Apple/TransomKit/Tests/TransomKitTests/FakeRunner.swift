import Foundation
import Synchronization
import TransomCore
@testable import TransomKit

/// A runner with one document, `/a`, which other programs change only at its start and its end, so
/// what a merge makes is never in doubt.
final class FakeRunner: Sendable {
    fileprivate enum Outside {
        case atStart(String)
        case atEnd(String)

        func made(to text: String) -> String {
            switch self {
            case let .atStart(added): added + text
            case let .atEnd(added): text + added
            }
        }
    }

    fileprivate struct Contents {
        var encoding = JSONValue.string("utf-8")
        // The first version is 1. Each has what another program did to make it, if one did.
        var versions: [(text: String, outside: Outside?)]
        var piece = Int.max
        var edits: [String: Int] = [:]
        var connection: Connection?
        var refusesToSave = false
        var refusals = ["refused": ErrorCode.notFound]
        /// Answers this many saves as if the file had just changed.
        var changesBeforeSaving = 0
        var isSaved = false
        var saves = 0
        var methods: [String] = []
        var conflicts: [Conflict] = []
        /// Whether the file is gone from the disk, and whether its state says so yet.
        var isDeleted = false
        var isKnownDeleted = false

        var state: JSONValue {
            .object([
                "path": .string("/a"), "file": .string(isKnownDeleted ? "missing" : "present"), "writable": .bool(true),
                "encoding": encoding, "unsaved": .bool(!isSaved),
                "conflicts": (try? JSONValue(encoding: conflicts)) ?? .null,
            ])
        }
    }

    final class Connection: MessageTransport {
        let messages: AsyncThrowingStream<[Data], any Error>
        private let arriving: AsyncThrowingStream<[Data], any Error>.Continuation
        private let runner: FakeRunner

        init(runner: FakeRunner) {
            self.runner = runner
            (messages, arriving) = AsyncThrowingStream.makeStream()
        }

        func send(_ message: Data) throws {
            let envelope = try Envelope(body: message)
            if let answer = try runner.answer(envelope) {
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

    fileprivate let contents: Mutex<Contents>

    /// Gives texts in pieces of at most `piece` bytes, if there's a limit.
    init(text: String, piece: Int = .max) {
        contents = Mutex(Contents(versions: [(text, nil)], piece: piece))
    }

    var text: String {
        contents.withLock { $0.versions.last?.text ?? "" }
    }

    var saves: Int {
        contents.withLock(\.saves)
    }

    var methods: [String] {
        contents.withLock(\.methods)
    }

    func connect() -> Connection {
        let connection = Connection(runner: self)
        contents.withLock { $0.connection = connection }
        return connection
    }

    func drop() {
        contents.withLock { $0.connection }?.close()
    }

    /// Says something nobody asked for just then.
    func tell(_ method: String, _ params: JSONValue) throws {
        try contents.withLock { $0.connection }?.give(Envelope(method: method, params: params))
    }

    func refuseToSave() {
        contents.withLock { $0.refusesToSave = true }
    }

    func changeBeforeSaving(times: Int) {
        contents.withLock { $0.changesBeforeSaving = times }
    }

    /// As when what's in the way isn't what it was.
    func refuseSavingAs() {
        contents.withLock { $0.refusals["document/saveAs"] = .outOfDate }
    }

    /// Says that some lines of the text conflict, as after a change on disk that made none to it.
    func add(_ conflicts: [Conflict]) throws {
        let (connection, message) = contents.withLock { contents in
            contents.conflicts = conflicts
            return (contents.connection, Self.stateChanged(contents))
        }
        try connection?.give(message)
    }

    func refuseToSettle() {
        contents.withLock { $0.refusals["document/resolve"] = .outOfDate }
    }

    func addAtStart(_ added: String) throws {
        try change(.atStart(added))
    }

    func addAtEnd(_ added: String) throws {
        try change(.atEnd(added))
    }

    private func change(_ outside: Outside) throws {
        let (connection, params) = try contents.withLock { contents in
            let before = contents.versions[contents.versions.count - 1].text
            contents.versions.append((outside.made(to: before), outside))
            let after = contents.versions[contents.versions.count - 1].text
            let params = JSONValue.object([
                "documentId": .string("doc_1"),
                "from": .integer(Int64(contents.versions.count - 1)),
                "version": .integer(Int64(contents.versions.count)),
                "changes": try Self.changes(from: before, to: after),
                "by": .object(["kind": .string("file")]),
                "state": contents.state,
            ])
            return (contents.connection, params)
        }
        try connection?.give(Envelope(method: "document/changed", params: params))
    }

    private func answer(_ request: Envelope) throws -> Envelope? {
        try contents.withLock { contents in
            contents.methods.append(request.method ?? "")
            let params = request.params ?? .null
            switch request.method {
            case let method? where contents.refusals[method] != nil:
                let error = contents.refusals[method].map { RunnerError(code: $0, message: "No.") }
                return Envelope(id: request.id, error: error)
            case "hello":
                return Envelope(id: request.id, result: .object([
                    "protocol": .object(["version": .integer(1), "oldest": .integer(1)]),
                    "features": .array([]), "signedIn": .bool(true),
                    "runner": .object([
                        "name": .string("Desk"), "version": .string("1"), "platform": .string("linux"),
                    ]),
                ]))
            case "document/open", "document/read":
                let give = request.method == "document/open" ? Self.open : Self.read
                return Envelope(id: request.id, result: try give(params, contents))
            case "document/edit", "document/resolve":
                let change = request.method == "document/edit" ? Self.edit : Self.resolve
                return Envelope(id: request.id, result: try change(params, &contents))
            case "document/setEncoding":
                contents.encoding = params.members["encoding"] ?? .null
                return Envelope(id: request.id, result: .object([
                    "version": .integer(Int64(contents.versions.count)), "state": contents.state,
                ]))
            case "documents/save":
                return Envelope(id: request.id, result: try Self.save(params, &contents))
            case "document/revert":
                return Envelope(id: request.id, result: try Self.revert(&contents))
            case "documents/listUnsaved":
                return Envelope(id: request.id, result: .object(["documents": .array([.object([
                    "documentId": .string("doc_2"), "path": .string("/b"), "version": .integer(1),
                    "conflicts": .integer(0),
                ])])]))
            default:
                return try Self.other(request, params, on: contents.connection)
            }
        }
    }

    private static func open(_ params: JSONValue, _ contents: Contents) throws -> JSONValue {
        let have = params.members["have"]?.members["version"]
        let current = contents.versions[contents.versions.count - 1].text
        var result: [String: JSONValue] = [
            "documentId": .string("doc_1"),
            "version": .integer(Int64(contents.versions.count)),
            "size": .integer(Int64(current.utf8.count)),
            "lines": .integer(Int64(current.utf8.count { $0 == UInt8(ascii: "\n") } + 1)),
            "state": contents.state,
        ]
        if let have = try have?.decode(as: Int.self) {
            result["from"] = .integer(Int64(have))
            result["changes"] = try changes(from: contents.versions[have - 1].text, to: current)
        } else {
            let text = DocumentText(current)
            let end = text.boundary(ByteOffset(min(contents.piece, text.end.bytes)))
            result["text"] = .string(text.string(from: 0, to: end))
        }
        return .object(result)
    }

    private static func read(_ params: JSONValue, _ contents: Contents) throws -> JSONValue {
        let asked = try params.decode(as: DocumentReadRequest.self)
        let text = DocumentText(contents.versions[Int(asked.version?.rawValue ?? 0) - 1].text)
        var start = text.boundary(asked.offset ?? 0)
        if let line = asked.line {
            start = ByteOffset(Int(text.rope.lineStart(transom.LineIndex(value: line)).value))
        }
        // At least a character, however small the pieces are.
        let length = max(min(asked.length.bytes, contents.piece), 4)
        let end = text.boundary(min((asked.offset ?? start) + ByteOffset(length), text.end))
        return .object([
            "offset": .integer(Int64(start.bytes)), "text": .string(text.string(from: start, to: end)),
            "size": .integer(Int64(text.end.bytes)),
            "line": .integer(text.rope.line(transom.ByteOffset(value: Int64(start.bytes))).value),
        ])
    }

    private static func edit(_ params: JSONValue, in contents: inout Contents) throws -> JSONValue {
        let edit = try params.decode(as: DocumentEdit.self)
        if !edit.changes.isEmpty, contents.edits[edit.editID] == nil {
            let base = Int(edit.version.rawValue)
            let outside = contents.versions[base...].compactMap(\.outside)
            precondition(outside.count == contents.versions.count - base, "an edit skipped one of the client's own")
            var text = try Change.apply(edit.changes, to: contents.versions[base - 1].text)
            contents.versions.append((text, nil))
            contents.edits[edit.editID] = contents.versions.count
            contents.isSaved = false
            if !outside.isEmpty {
                for change in outside {
                    text = change.made(to: text)
                }
                contents.versions.append((text, .atEnd("")))
            }
        }
        let own = contents.edits[edit.editID] ?? Int(edit.version.rawValue)
        var result: [String: JSONValue] = ["version": .integer(Int64(own)), "state": contents.state]
        if own < contents.versions.count {
            result["merged"] = .object([
                "version": .integer(Int64(contents.versions.count)),
                "changes": try changes(
                    from: contents.versions[own - 1].text, to: contents.versions[contents.versions.count - 1].text
                ),
            ])
        }
        return .object(result)
    }

    private static func resolve(_ params: JSONValue, in contents: inout Contents) throws -> JSONValue {
        let resolution = try params.decode(as: ConflictResolution.self)
        let own = contents.versions.count
        precondition(Int(resolution.version.rawValue) == own, "it was settled in an old text")
        contents.conflicts.removeAll { resolution.conflictIDs.contains($0.conflictID) }
        let text = try Change.apply(resolution.changes, to: contents.versions[own - 1].text)
        contents.versions.append((text, nil))
        return .object([
            "version": .integer(Int64(own)), "state": contents.state,
            "merged": .object([
                "version": .integer(Int64(own + 1)), "changes": try JSONValue(encoding: resolution.changes),
            ]),
        ])
    }

    fileprivate static func changes(from before: String, to after: String) throws -> JSONValue {
        before == after ? .array([]) : try JSONValue(encoding: [
            Change(start: 0, end: ByteOffset(endOf: before), text: after),
        ])
    }
}

/// Finishing with the document.
extension FakeRunner {
    fileprivate static func stateChanged(_ contents: Contents) -> Envelope {
        let version = JSONValue.integer(Int64(contents.versions.count))
        return Envelope(method: "document/changed", params: .object([
            "documentId": .string("doc_1"), "from": version, "version": version, "changes": .array([]),
            "by": .object(["kind": .string("file")]), "state": contents.state,
        ]))
    }

    /// Deletes the file, without saying so.
    func deleteFile() {
        contents.withLock { $0.isDeleted = true }
    }

    fileprivate static func save(_ params: JSONValue, _ contents: inout Contents) throws -> JSONValue {
        let asked = try params.decode(as: DocumentSave.self)
        if contents.isDeleted, asked.documents.first?.ifPresent == true {
            contents.isKnownDeleted = true
            try contents.connection?.give(stateChanged(contents))
            contents.changesBeforeSaving = 1
        }
        contents.saves += 1
        var refusal: ErrorCode? = contents.refusesToSave ? .writeFailed : nil
        if contents.changesBeforeSaving > 0 {
            contents.changesBeforeSaving -= 1
            refusal = .outOfDate
        }
        contents.isSaved = refusal == nil
        let saved = refusal.map { code in
            ["error": JSONValue.object(["code": .integer(Int64(code.rawValue)), "message": .string("No room.")])]
        } ?? ["state": contents.state]
        return .object(["documents": .array([.object(saved)])])
    }

    /// Goes back to the first text.
    fileprivate static func revert(_ contents: inout Contents) throws -> JSONValue {
        let own = contents.versions.count
        let changes = try changes(from: contents.versions[own - 1].text, to: contents.versions[0].text)
        contents.versions.append((contents.versions[0].text, nil))
        contents.isSaved = true
        return .object([
            "version": .integer(Int64(own)), "state": contents.state,
            "merged": .object(["version": .integer(Int64(own + 1)), "changes": changes]),
        ])
    }
}

/// What has nothing to do with the document.
extension FakeRunner {
    private static func other(
        _ request: Envelope, _ params: JSONValue, on connection: Connection?
    ) throws -> Envelope? {
        switch request.method {
        case "search/text": try search(params, as: request.id, on: connection)
        case "never/answered", "cancel": nil
        case "echo": Envelope(id: request.id, result: params)
        default: Envelope(id: request.id, result: .object([:]))
        }
    }

    /// Finds one match of anything but `never`, which it goes on looking for.
    private static func search(
        _ params: JSONValue, as id: Int64?, on connection: Connection?
    ) throws -> Envelope? {
        guard let id, params.members["query"] != .string("never") else {
            return nil
        }
        let match = TextMatch(start: 0, end: 5, line: 0, lineStart: 0, text: "total")
        let found = SearchFound(id: id, files: [FoundText(path: "/a", revision: "r_1", matches: [match])])
        try connection?.give(Envelope(method: "search/found", params: try JSONValue(encoding: found)))
        let result = TextSearchResult(files: 1, matches: 1, limited: false)
        return Envelope(id: id, result: try JSONValue(encoding: result))
    }
}

extension FakeRunner {
    func refuse(_ method: String, with code: ErrorCode) {
        contents.withLock { $0.refusals[method] = code }
    }
}
