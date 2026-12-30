/// A client's side of the conversation with one runner, across lost connections. It never touches
/// the network: whoever holds the connection sends what `next()` returns, and passes on what arrives
/// with `receive(_:)`.
public final class RunnerSession {
    private enum Phase {
        case disconnected, connected, greeting, greeted, signingIn, ready
    }

    private enum AwaitedAnswer {
        case caller
        case greeting
        case signIn
        case pairing
        case save(count: Int)
        case document(OpenDocument, DocumentRequest)
    }

    /// Whether the runner and this client can work together, once it's known.
    public private(set) var agreement: ProtocolAgreement?
    /// Which runner this is, once it has said.
    public private(set) var runner: RunnerInfo?

    private let options: SessionOptions
    private var phase = Phase.disconnected
    private var nonce = ""
    private var lastID: Int64 = 0
    private var awaited: [Int64: AwaitedAnswer] = [:]
    private var asked: [Envelope] = []
    private(set) var documents: [OpenDocument]
    private var saves = SaveQueue()
    private var unhandled: [Envelope] = []

    /// Starts with no connection, and the documents kept from an earlier session.
    public init(options: SessionOptions, kept: [KeptDocument] = []) {
        self.options = options
        documents = kept.map { OpenDocument(kept: $0, newID: options.newID) }
    }

    /// Whether the runner takes requests on this connection.
    public var isReady: Bool {
        phase == .ready
    }

    var isAwaitingAnswer: Bool {
        !awaited.isEmpty
    }

    /// Starts a new conversation on a new connection.
    public func connected() {
        phase = .connected
    }

    /// Drops what was waiting for an answer, and keeps every document.
    public func disconnected() {
        phase = .disconnected
        nonce = ""
        awaited = [:]
        asked = []
        saves = SaveQueue()
        for document in documents {
            document.disconnected()
        }
        documents.removeAll { $0.isClosed }
    }

    /// Asks for something the session doesn't ask for by itself. Its answer comes from `received()`.
    @discardableResult
    public func request(_ method: String, params: some Encodable) throws -> Int64 {
        let envelope = try envelope(method, params: JSONValue(encoding: params))
        asked.append(envelope)
        return lastID
    }

    /// Stops a request that hasn't been answered.
    public func cancel(_ id: Int64) throws {
        asked.append(Envelope(method: "cancel", params: try JSONValue(encoding: Cancel(id: id))))
    }

    /// Follows a file. One that's open already is given back, and one that turns out to be open under
    /// another path says so with `sameAs`. One the runner refused is tried again.
    ///
    /// A file with more bytes than `largest` is refused, if there's a limit.
    public func open(_ path: String, largest: Int? = nil) -> OpenDocument {
        // Byte for byte, since Linux takes two ways of writing a letter as two files.
        if let open = documents.first(where: { $0.path.utf8.elementsEqual(path.utf8) && !$0.isLeaving && !$0.isLost }) {
            open.isClosing = false
            if open.step == .stopped {
                open.disconnected()
                open.largest = largest
            }
            return open
        }
        let document = OpenDocument(path: path, newID: options.newID)
        document.largest = largest
        documents.append(document)
        return document
    }

    public func document(withID id: String) -> OpenDocument? {
        documents.first { ($0.followedID == id || $0.shared.documentID == id) && !$0.isLeaving && !$0.isLost }
    }

    /// Saves documents once everything typed in them has been answered. One that can't be saved is
    /// left out, which its `state` or `refusal` explains, and a lost connection forgets the rest.
    public func save(_ saved: [OpenDocument]) {
        save(saved.map { ($0, nil) })
    }

    /// The same, each in an encoding when it has one, whatever its file has now.
    func save(_ saved: [(document: OpenDocument, encoding: String?)]) {
        saves.add(saved)
    }

    /// What has to be on this computer's disk for nothing typed to be lost, whenever the app is
    /// killed. It's written after every call that changes a document.
    public func kept() -> [KeptDocument] {
        documents.filter(\.hasUnanswered).map(\.kept)
    }

    /// The messages since it was last called that the session leaves to its caller.
    public func received() -> [Envelope] {
        defer { unhandled = [] }
        return unhandled
    }

    /// The next message to send, if one is due.
    public func next() throws -> Envelope? {
        switch phase {
        case .disconnected, .greeting, .signingIn:
            nil
        case .connected:
            try greet()
        case .greeted:
            try nextBeforeSignedIn()
        case .ready:
            try nextSignedIn()
        }
    }

    /// Takes a message from the runner. An error means the conversation can't go on, and the
    /// connection should be closed.
    public func receive(_ envelope: Envelope) throws {
        if let id = envelope.id {
            if let answer = awaited.removeValue(forKey: id) {
                try take(envelope, as: answer)
            }
        } else if envelope.method == "document/changed" {
            let changed = try (envelope.params ?? .null).decode(as: DocumentChanged.self)
            try document(withID: changed.documentID)?.changed(changed)
        } else {
            unhandled.append(envelope)
        }
    }

    private func take(_ envelope: Envelope, as answer: AwaitedAnswer) throws {
        switch answer {
        case .caller:
            unhandled.append(envelope)
        case .greeting:
            try greeted(envelope)
        case .signIn:
            runner = try envelope.answer(as: SignInResult.self).runner
            phase = .ready
        case .pairing:
            try paired(envelope)
        case let .save(count):
            if try saves.answered(envelope, sent: count) {
                unhandled.append(envelope)
            }
        case let .document(document, request):
            try document.answered(request, with: envelope)
            if case .open = request, document.step == .follow, !document.hasUnanswered {
                mergeIfOpenAlready(document)
            }
        }
    }

    // Leaves one document for each file, since the runner sends this connection only one set of changes.
    private func mergeIfOpenAlready(_ document: OpenDocument) {
        let other = documents.first {
            $0 !== document && !$0.isLeaving && !$0.isLost && $0.followedID == document.followedID
        }
        guard let other else {
            return
        }
        other.isClosing = false
        document.sameAs = other
        document.isClosed = true
        documents.removeAll { $0 === document }
        saves.replace(document, with: other)
    }

    private func envelope(_ method: String, params: JSONValue) -> Envelope {
        lastID += 1
        return Envelope(id: lastID, method: method, params: params)
    }

    private func send(_ method: String, params: some Encodable, awaiting answer: AwaitedAnswer) throws -> Envelope {
        let envelope = envelope(method, params: try JSONValue(encoding: params))
        awaited[lastID] = answer
        return envelope
    }

    private func greet() throws -> Envelope {
        phase = .greeting
        let hello = Hello(
            protocol: .current, features: [], client: options.client, interactive: options.interactive
        )
        return try send("hello", params: hello, awaiting: .greeting)
    }

    private func greeted(_ envelope: Envelope) throws {
        let result = try envelope.answer(as: HelloResult.self)
        agreement = ProtocolVersions.agreement(app: .current, runner: result.protocol)
        nonce = result.nonce ?? ""
        runner = result.runner
        phase = result.signedIn && agreement == .compatible ? .ready : .greeted
    }

    private func nextBeforeSignedIn() throws -> Envelope? {
        guard agreement == .compatible else {
            return nil
        }
        if let identity = options.identity, let deviceID = identity.deviceID, !deviceID.isEmpty {
            return try signIn(identity, deviceID: deviceID)
        }
        return nextAsked()
    }

    private func signIn(_ identity: DeviceIdentity, deviceID: String) throws -> Envelope {
        let text = SignInText.data(keyHash: identity.keyHash, deviceID: deviceID, nonce: nonce)
        let signature = try identity.sign(text)
        phase = .signingIn
        return try send("auth/signIn", params: SignIn(deviceId: deviceID, signature: signature), awaiting: .signIn)
    }

    private func paired(_ envelope: Envelope) throws {
        unhandled.append(envelope)
        guard !envelope.isRefused, let identity = options.identity else {
            return
        }
        identity.deviceID = try envelope.answer(as: PairResult.self).deviceId
    }

    private func nextAsked() -> Envelope? {
        guard !asked.isEmpty else {
            return nil
        }
        let envelope = asked.removeFirst()
        if let id = envelope.id {
            awaited[id] = envelope.method == "pairing/pair" ? .pairing : .caller
        }
        return envelope
    }

    private func nextSignedIn() throws -> Envelope? {
        if let envelope = nextAsked() {
            return envelope
        }
        // A file being opened can turn out to be one that's closing, whose close would stop both.
        let canClose = !documents.contains { $0.step == .open || $0.step == .opening }
        for document in documents {
            if let due = try document.next(canClose: canClose) {
                return try send(due.method, params: due.params, awaiting: .document(document, due.request))
            }
        }
        documents.removeAll { $0.isClosed }
        if let document = try saves.nextToEncode(), let due = try document.next(canClose: canClose) {
            return try send(due.method, params: due.params, awaiting: .document(document, due.request))
        }
        guard let save = saves.next() else {
            return nil
        }
        return try send("documents/save", params: save, awaiting: .save(count: save.documents.count))
    }
}
