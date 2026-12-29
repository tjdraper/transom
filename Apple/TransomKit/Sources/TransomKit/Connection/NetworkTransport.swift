import Foundation
import Network
import Synchronization

/// A connection to a runner's Unix socket, or to one of its addresses over TLS.
public final class NetworkTransport: MessageTransport {
    // What waits while macOS asks about the local network, long enough for a person to answer.
    private static let longestWait = Duration.seconds(60)
    private static let secondsToConnect = 10

    public let messages: AsyncThrowingStream<[Data], any Error>
    private let arriving: AsyncThrowingStream<[Data], any Error>.Continuation
    private let connection: NWConnection
    private let isLimitRaised: Mutex<Bool>

    private init(connection: NWConnection, isSignedIn: Bool) {
        self.connection = connection
        isLimitRaised = Mutex(isSignedIn)
        (messages, arriving) = AsyncThrowingStream.makeStream()
    }

    /// Connects to the runner on this computer.
    public static func local(socketPath: String) async throws -> NetworkTransport {
        try await connect(to: .unix(path: socketPath), using: NWParameters(tls: nil), isSignedIn: true)
    }

    /// Connects to whichever address answers first with the pinned key. All are tried at once, since
    /// which of them work depends on the network this computer is on.
    public static func network(addresses: [String], keyHash: String) async throws -> NetworkTransport {
        let endpoints = addresses.compactMap(RunnerAddress.endpoint)
        let sawWrongKey = Atomic(false)
        let winner = await withTaskGroup(of: NetworkTransport?.self) { group in
            for endpoint in endpoints {
                group.addTask {
                    let tls = PinnedKey.tlsOptions(keyHash: keyHash) {
                        sawWrongKey.store(true, ordering: .relaxed)
                    }
                    let tcp = NWProtocolTCP.Options()
                    tcp.connectionTimeout = secondsToConnect
                    tcp.noDelay = true
                    let parameters = NWParameters(tls: tls, tcp: tcp)
                    return try? await connect(to: endpoint, using: parameters, isSignedIn: false)
                }
            }
            var winner: NetworkTransport?
            for await transport in group {
                if winner == nil, let transport {
                    winner = transport
                    group.cancelAll()
                } else {
                    transport?.close()
                }
            }
            return winner
        }
        guard let winner else {
            throw sawWrongKey.load(ordering: .relaxed) ? ConnectionFailure.wrongKey : .unreachable
        }
        return winner
    }

    public func send(_ message: Data) throws {
        let framed = try FrameWriter.frame(message)
        connection.send(content: framed, completion: .contentProcessed { [connection] error in
            if error != nil {
                connection.cancel()
            }
        })
    }

    public func raiseLimit() {
        isLimitRaised.withLock { $0 = true }
    }

    public func close() {
        connection.cancel()
    }

    private static func connect(
        to endpoint: NWEndpoint, using parameters: NWParameters, isSignedIn: Bool
    ) async throws -> NetworkTransport {
        let transport = NetworkTransport(
            connection: NWConnection(to: endpoint, using: parameters), isSignedIn: isSignedIn
        )
        let waiting = Mutex<CheckedContinuation<Void, any Error>?>(nil)
        let expiry = Task {
            try await Task.sleep(for: longestWait)
            if waiting.withLock({ $0 != nil }) {
                transport.connection.cancel()
            }
        }
        defer { expiry.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { ready in
                waiting.withLock { $0 = ready }
                transport.connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        waiting.withLock { $0.take() }?.resume()
                    // It goes on by itself once someone allows it.
                    case let .waiting(error) where isAwaitingPermission(error):
                        break
                    case .waiting, .failed:
                        transport.connection.cancel()
                    case .cancelled:
                        waiting.withLock { $0.take() }?.resume(throwing: ConnectionFailure.unreachable)
                        transport.arriving.finish()
                    default:
                        break
                    }
                }
                transport.connection.start(queue: DispatchQueue(label: "transom.connection"))
            }
        } onCancel: {
            transport.connection.cancel()
        }
        transport.receive(into: FrameReader(limit: isSignedIn ? FrameLimit.signedIn : FrameLimit.unauthenticated))
        return transport
    }

    // What macOS says while it asks whether the app can reach the local network, or after a no.
    private static func isAwaitingPermission(_ error: NWError) -> Bool {
        if case let .dns(code) = error {
            return code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied)
        }
        return false
    }

    // The reader is handed from one callback to the next, all on the connection's queue.
    private func receive(into reader: sending FrameReader) {
        let box = ReaderBox(reader: reader)
        receive(into: box)
    }

    private func receive(into box: ReaderBox) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [self] data, _, isComplete, error in
            if let data, !data.isEmpty {
                do {
                    let isRaised = isLimitRaised.withLock(\.self)
                    let bodies = try box.bodies(adding: data, isRaised: isRaised)
                    if !bodies.isEmpty {
                        arriving.yield(bodies)
                    }
                } catch {
                    arriving.finish(throwing: error)
                    connection.cancel()
                    return
                }
            }
            if isComplete || error != nil {
                connection.cancel()
                return
            }
            receive(into: box)
        }
    }
}

private final class ReaderBox: Sendable {
    private let reader: Mutex<FrameReader>

    init(reader: sending FrameReader) {
        self.reader = Mutex(reader)
    }

    func bodies(adding data: Data, isRaised: Bool) throws -> [Data] {
        try reader.withLock { reader in
            if isRaised {
                reader.limit = FrameLimit.signedIn
            }
            reader.append(data)
            var bodies: [Data] = []
            while let body = try reader.next() {
                bodies.append(body)
            }
            return bodies
        }
    }
}
