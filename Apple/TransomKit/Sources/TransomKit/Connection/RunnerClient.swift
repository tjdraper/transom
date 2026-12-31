import Foundation

/// Stays connected to one runner, off the main thread, and holds the conversation with it.
public actor RunnerClient {
    struct Follower {
        let document: OpenDocument
        let link: DocumentLink
    }

    // §3 of the spec: how long a request can go unanswered before asking whether the runner is there,
    // and how long it has to say so.
    private static let patience = Duration.seconds(10)
    private static let pingPatience = Duration.seconds(5)

    public nonisolated let events: AsyncStream<RunnerEvent>
    let report: AsyncStream<RunnerEvent>.Continuation

    let session: RunnerSession
    var followers: [Follower] = []
    var settling: [Settling] = []
    let edits: KeptEdits
    var isKeepingEdits = true
    var writingTexts: [UUID: Task<Void, Never>] = [:]
    let client: ClientInfo
    let identity: PairedIdentity?
    let connect: @Sendable () async throws -> any MessageTransport
    private let retrying: RetryPolicy

    var transport: (any MessageTransport)?
    private var state = ConnectionState.connecting
    private var running: Task<Void, Never>?
    private var retrySignal: CheckedContinuation<Void, Never>?
    private var isRetryDue = false
    var isStopped = false
    private var failures = 0
    private var answers: [Int64: CheckedContinuation<JSONValue, any Error>] = [:]
    /// Who hears what each search finds, by its request's ID, until it's answered.
    var searches: [Int64: AsyncThrowingStream<TextSearchStep, any Error>.Continuation] = [:]
    private var messagesReceived = 0
    private var watchdog: Task<Void, Never>?

    /// `keptEdits` is a folder for this runner alone. A text no larger than `smallText` is written there with
    /// its first unanswered edit, and a larger one only when the connection is gone. An `interactive` one has
    /// someone at it who can answer the runner's questions.
    public init(
        client: ClientInfo,
        interactive: Bool = true,
        identity: PairedIdentity?,
        keptEdits: URL,
        retrying: RetryPolicy,
        smallText: ByteOffset = ByteOffset(1 << 20),
        connect: @escaping @Sendable () async throws -> any MessageTransport
    ) {
        self.client = client
        self.identity = identity
        self.connect = connect
        self.retrying = retrying
        edits = KeptEdits(folder: keptEdits, smallText: smallText)
        let kept = edits.read()
        session = RunnerSession(
            options: SessionOptions(
                client: client,
                interactive: interactive,
                identity: identity.map { DeviceIdentity(deviceID: $0.deviceID, keyHash: $0.keyHash, sign: $0.sign) },
                newID: { UUID().uuidString }
            ),
            kept: kept
        )
        (events, report) = AsyncStream.makeStream()
    }

    /// Connects, and goes on connecting again until `stop()`.
    public func start() {
        guard running == nil, !isStopped else {
            return
        }
        do {
            try edits.adopt(session.documents)
        } catch {
            setKeepingEdits(false)
        }
        if edits.hasUnreadable {
            setKeepingEdits(false)
        }
        // Each is followed only until its edits are answered, unless someone opens it.
        for document in session.documents {
            document.close()
        }
        running = Task { await run() }
    }

    /// Lets go of the connection and of the folder of kept edits, for good.
    public func stop() {
        pump()
        isStopped = true
        running?.cancel()
        transport?.close()
        transport = nil
        retrySignal?.resume()
        retrySignal = nil
        stopSettling()
        report.finish()
    }

    /// Tries to connect now, or, when connected, checks that the runner is still there. It's for when
    /// the network changes, the computer wakes, or a person comes back to the app.
    public func retry() {
        failures = 0
        if transport != nil {
            checkConnection()
        } else {
            isRetryDue = true
            retrySignal?.resume()
            retrySignal = nil
        }
    }

    /// Puts everything typed so far on this computer's disk, or on its way to the runner.
    public func settle() async {
        pump()
        while let writing = writingTexts.values.first {
            await writing.value
        }
    }

    /// Asks the runner for something, and waits for the answer.
    public func request<Answer: Decodable & Sendable>(
        _ method: String, _ params: some Encodable & Sendable, as type: Answer.Type = Answer.self
    ) async throws -> Answer {
        try await answer(to: method, params).decode(as: type)
    }

    /// `onAsking` is given the request's ID before it's sent.
    func answer(
        to method: String, _ params: some Encodable & Sendable, onAsking: ((Int64) -> Void)? = nil
    ) async throws -> JSONValue {
        guard session.isReady, transport != nil else {
            throw NotConnected()
        }
        let id = try session.request(method, params: params)
        onAsking?(id)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { answer in
                answers[id] = answer
                pump()
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: Int64) {
        guard answers[id] != nil else {
            return
        }
        // Cancelling can't fail to encode, and a request that isn't cancelled is only answered in full.
        try? session.cancel(id)
        pump()
    }

    // MARK: Connecting

    private func run() async {
        while !Task.isCancelled {
            isRetryDue = false
            do {
                let transport = try await connect()
                if isStopped {
                    transport.close()
                    return
                }
                self.transport = transport
                session.connected()
                pump()
                for try await messages in transport.messages {
                    try take(messages)
                }
                disconnected(state.isRefused ? nil : .offline)
            } catch ConnectionFailure.wrongKey {
                disconnected(.refused(.wrongKey))
            } catch let error as RunnerError where error.code == .signInFailed || error.code == .unauthenticated {
                disconnected(.refused(.notPaired))
            } catch {
                disconnected(state.isRefused ? nil : .offline)
            }
            await waitToRetry()
        }
    }

    private func disconnected(_ newState: ConnectionState?) {
        transport?.close()
        transport = nil
        watchdog?.cancel()
        watchdog = nil
        takeTyped()
        session.disconnected()
        keepEdits()
        updateLinks()
        let lost = answers
        answers = [:]
        searches = [:]
        for answer in lost.values {
            answer.resume(throwing: NotConnected())
        }
        stopSettling()
        failures += 1
        if let newState {
            set(newState)
        }
    }

    private func waitToRetry() async {
        if isRetryDue || Task.isCancelled {
            return
        }
        var timer: Task<Void, Never>?
        // Nothing announces that another computer is back, so only a timer notices. It slows down, and
        // coming back to the app, waking, and changing networks all try at once.
        if !state.isRefused, let delay = retrying.delay(afterFailures: failures) {
            timer = Task { [weak self] in
                try? await Task.sleep(for: delay)
                if !Task.isCancelled {
                    await self?.stopWaiting()
                }
            }
        }
        await withCheckedContinuation { retrySignal = $0 }
        timer?.cancel()
    }

    private func stopWaiting() {
        retrySignal?.resume()
        retrySignal = nil
    }

    private func set(_ newState: ConnectionState) {
        if state != newState {
            state = newState
            report.yield(.state(newState))
        }
    }
}

// MARK: - Messages

extension RunnerClient {
    /// Sends everything that's due, once this computer's disk has what it needs to be sent again.
    func pump() {
        takeTyped()
        do {
            var due: [Data] = []
            while transport != nil, let envelope = try session.next() {
                due.append(try envelope.encoded())
            }
            keepEdits()
            for message in due {
                try transport?.send(message)
            }
        } catch {
            // Closing ends the messages, which is where a lost connection is dealt with.
            transport?.close()
        }
        updateLinks()
        resumeSettled()
        watchForSilence()
    }

    private func take(_ messages: [Data]) throws {
        messagesReceived += 1
        for message in messages {
            let envelope = try Envelope(body: message)
            if envelope.method == "connection/closing" {
                let closing = try (envelope.params ?? .null).decode(as: Closing.self)
                if closing.reason == "revoked" {
                    set(.refused(.notPaired))
                }
                continue
            }
            try session.receive(envelope)
            try takeAgreement()
            for received in session.received() {
                try pass(on: received)
            }
        }
        pump()
    }

    private func takeAgreement() throws {
        switch session.agreement {
        case .updateApp: set(.refused(.updateApp))
        case .updateRunner: set(.refused(.updateRunner))
        case .compatible, nil: break
        }
        if session.isReady, let runner = session.runner, state != .connected(runner) {
            transport?.raiseLimit()
            failures = 0
            set(.connected(runner))
        }
    }

    private func pass(on envelope: Envelope) throws {
        if let id = envelope.id {
            searches[id] = nil
            guard let answer = answers.removeValue(forKey: id) else {
                return
            }
            if let error = envelope.error {
                answer.resume(throwing: error)
            } else {
                answer.resume(returning: envelope.result ?? .null)
            }
            return
        }
        let params = envelope.params ?? .null
        switch envelope.method {
        case "projects/changed":
            report.yield(.projects(try params.decode(as: ProjectList.self).projects))
        case "folders/changed":
            report.yield(.foldersChanged(try params.decode(as: PathList.self).paths))
        case "editorConfig/changed", "git/changed":
            try passOnProjectChange(envelope.method, params)
        case "search/found":
            try passOnFound(params)
        case "pairing/completed":
            report.yield(.paired(try params.decode(as: PairingCompleted.self)))
        case "documents/unsaved":
            report.yield(.unsaved(try params.decode(as: UnsavedDocuments.self)))
        default:
            break
        }
    }
}

extension RunnerClient {
    private func passOnProjectChange(_ method: String?, _ params: JSONValue) throws {
        if let id = try params.decode(as: ProjectReference.self).id {
            let isCommit = method == "git/changed"
            report.yield(isCommit ? .lastCommitChanged(projectID: id) : .editorConfigChanged(projectID: id))
        }
    }
}

// MARK: - Noticing a connection that's gone

extension RunnerClient {
    // Runs only while an answer is due.
    private func watchForSilence() {
        guard transport != nil, session.isAwaitingAnswer else {
            watchdog?.cancel()
            watchdog = nil
            return
        }
        guard watchdog == nil else {
            return
        }
        let received = messagesReceived
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            if !Task.isCancelled {
                await self?.wasPatient(since: received)
            }
        }
    }

    private func wasPatient(since received: Int) {
        watchdog = nil
        if messagesReceived == received {
            checkConnection()
        } else {
            watchForSilence()
        }
    }

    private func checkConnection() {
        let received = messagesReceived
        if session.isReady {
            _ = try? session.request("ping", params: Nothing())
        }
        watchdog?.cancel()
        // Set first, so sending the ping doesn't start another.
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: Self.pingPatience)
            if !Task.isCancelled {
                await self?.giveUp(unlessHeardSince: received)
            }
        }
        pump()
    }

    private func giveUp(unlessHeardSince received: Int) {
        watchdog = nil
        if messagesReceived == received {
            transport?.close()
        } else {
            watchForSilence()
        }
    }
}
