import Foundation
import Testing
@testable import TransomKit

extension JSONValue {
    var members: [String: JSONValue] {
        if case let .object(members) = self {
            return members
        }
        return [:]
    }
}

/// A device in an exchange, with its session and the IDs its requests have in the fixture.
final class ExchangeDevice {
    private let name: String
    private let options: SessionOptions
    private let names: ExchangeNames
    private var session: RunnerSession
    private var ids: [Int64: Int64] = [:]
    private var isHeld = false

    init(name: String, connection: Exchange.Connection, names: ExchangeNames) {
        self.name = name
        self.names = names
        var made = 0
        var identity: DeviceIdentity?
        if connection.transport == "tls" {
            identity = DeviceIdentity(deviceID: connection.deviceId, keyHash: connection.keyHash ?? "") { text in
                "signed \(String(validating: text, as: UTF8.self) ?? "")"
            }
        }
        options = SessionOptions(client: connection.client, interactive: connection.interactive, identity: identity) {
            made += 1
            return "\(name)-\(made)"
        }
        session = RunnerSession(options: options)
        session.connected()
    }

    func take(_ step: ExchangeStep, at index: Int) throws {
        if let message = step.client {
            isHeld = false
            try expect(message, at: index)
        } else if let message = step.runner {
            try expectNothing(at: index)
            try receive(names.fill(message), at: index)
        } else if step.drops == true {
            session.disconnected()
            ids = [:]
        } else if step.connects == true {
            session.connected()
        } else if step.relaunches == true {
            try relaunch()
        } else if let scrolling = step.scrolls {
            try document(scrolling.documentId, at: index).want(line: scrolling.line)
        } else if let showing = step.shows {
            try show(showing, at: index)
        } else {
            isHeld = true
            try act(step, at: index)
        }
    }

    /// What's typed is held until the next step from the client, so there can be something to send.
    func expectNothing(at index: Int) throws {
        if isHeld {
            return
        }
        let message = try session.next()
        try #require(message == nil, "step \(index): \(name) sent what the exchange doesn't have")
    }

    private func act(_ step: ExchangeStep, at index: Int) throws {
        if let typing = step.types {
            try document(typing.documentId, at: index).type(typing.changes)
        } else if let saving = step.saves {
            session.save(try saving.documentIds.map { try document($0, at: index) })
        } else if let resolving = step.resolves {
            try document(resolving.documentId, at: index).resolve(resolving.conflictIds, changes: resolving.changes)
        } else if let reverting = step.reverts {
            try document(reverting.documentId, at: index).revert()
        } else {
            Issue.record("step \(index) does nothing")
        }
    }

    private func relaunch() throws {
        let data = try KeptDocument.data(for: session.kept())
        session = RunnerSession(options: options, kept: try KeptDocument.documents(from: data))
        ids = [:]
    }

    private func number(of id: JSONValue?, at index: Int) throws -> Int64 {
        try #require(id, "step \(index): the message has no ID").decode(as: Int64.self)
    }

    private func document(_ id: String, at index: Int) throws -> OpenDocument {
        try #require(session.document(withID: id), "step \(index): \(name) hasn't opened \(id)")
    }

    private func expect(_ message: JSONValue, at index: Int) throws {
        let method = try #require(message.members["method"]).decode(as: String.self)
        let wanted = message.members["params"] ?? .null
        var sent = try session.next()
        if sent == nil {
            try ask(method, params: names.fill(wanted), at: index)
            sent = try session.next()
        }
        let got = try #require(sent, "step \(index): \(name) has nothing to send, not \(method)")
        try #require(got.method == method, "step \(index): \(name) sent \(got.method ?? ""), not \(method)")
        if let id = got.id {
            ids[try number(of: message.members["id"], at: index)] = id
        }
        if method == "cancel" {
            return
        }
        var want = wanted.members
        var have = try #require(got.params).members
        if method == "document/edit" {
            try compareEdits(&want, &have, at: index)
        }
        #expect(
            names.match(.object(want), .object(have)),
            "step \(index): \(name) sent \(method) \(have), not \(want)"
        )
    }

    /// Two ways of writing the same edit are both right, so they're compared by the text they make.
    private func compareEdits(
        _ want: inout [String: JSONValue],
        _ have: inout [String: JSONValue],
        at index: Int
    ) throws {
        let id = try #require(want["documentId"]).decode(as: String.self)
        let base = try document(id, at: index).shared.text
        let removed = want.removeValue(forKey: "changes")
        let fixed = try #require(removed).decode(as: [Change].self)
        let wanted = try base.applying(fixed)
        let sent = have.removeValue(forKey: "changes")
        let changes = try #require(sent).decode(as: [Change].self)
        let made = try base.applying(changes)
        #expect(made == wanted, "step \(index): \(name) sent the changes \(changes)")
    }

    /// Asks for what a session never asks for by itself.
    private func ask(_ method: String, params: JSONValue, at index: Int) throws {
        switch method {
        case "document/open":
            let open = try params.decode(as: DocumentOpenRequest.self)
            _ = session.open(open.path, largest: open.largest)
        case "document/close":
            try document(try params.decode(as: DocumentReference.self).documentID, at: index).close()
        case "document/setEncoding":
            let id = try #require(params.members["documentId"]).decode(as: String.self)
            let encoding = try #require(params.members["encoding"]).decode(as: String.self)
            try document(id, at: index).setEncoding(encoding, reread: params.members["reread"] == .bool(true))
        case "cancel":
            try session.cancel(try #require(ids[try number(of: params.members["id"], at: index)]))
        case "hello", "auth/signIn", "document/edit", "document/upload", "document/read":
            Issue.record("step \(index): \(name) should have sent \(method) by itself")
        default:
            try session.request(method, params: params)
        }
    }

    private func receive(_ message: JSONValue, at index: Int) throws {
        var envelope = try Envelope(body: JSONEncoder().encode(message))
        if let id = message.members["id"] {
            let number = try number(of: id, at: index)
            let sent = try #require(ids[number], "step \(index): \(name) didn't send that request")
            envelope.id = sent
        }
        // A refused sign-in ends the conversation, which the exchange shows as the connection dropping.
        do {
            try session.receive(envelope)
        } catch {
            if !envelope.isRefused {
                throw error
            }
        }
    }

    private func show(_ want: ExchangeStep.Showing, at index: Int) throws {
        if let agreement = want.agreement {
            #expect(session.agreement == agreement, "step \(index): \(name)")
            return
        }
        let document = try document(try #require(want.documentId), at: index)
        let text = try #require(want.text)
        let shown = document.reading?.beginning ?? document.text
        #expect(shown == DocumentText(text), "step \(index): \(name) shows \(shown.string)")
        #expect(document.state.unsaved == want.unsaved, "step \(index): unsaved on \(name)")
        let others = try document.state.conflicts.map { conflict in
            Array(try #require(conflict.other.text, "step \(index): a conflict has no other text").utf8)
        }
        #expect(others == (want.conflicts ?? []).map { Array($0.utf8) }, "step \(index): conflicts on \(name)")
    }
}
