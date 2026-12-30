#if os(macOS)
import AppKit
import CryptoKit
import Foundation
import Network
import Observation
import os
import TransomKit

/// Every runner this Mac can use, with a connection to each.
@Observable
final class Runners {
    private static let logger = Logger(subsystem: "transom.app", category: "runners")
    private static let namesKey = "RunnerNames"
    private static let clientInfo = ClientInfo(
        kind: "app",
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
        platform: "macOS"
    )

    let thisMac: Runner
    private(set) var others: [Runner] = []
    /// Why the paired runners couldn't be read, when they couldn't.
    private(set) var failure: String?
    @ObservationIgnored private var socketWatcher: SocketWatcher?
    @ObservationIgnored private let outdated: OutdatedRunner
    @ObservationIgnored private let network = NWPathMonitor()
    @ObservationIgnored private var watching: [Task<Void, Never>] = []

    var all: [Runner] {
        [thisMac] + others
    }

    init() {
        let socketPath = RunnerAddress.socketPath
        outdated = OutdatedRunner(socketPath: socketPath)
        thisMac = Runner(
            id: Runner.thisMacID, name: String(localized: "This Mac"), paired: nil,
            client: RunnerClient(
                client: Self.clientInfo, identity: nil, keptEdits: Self.keptEdits(for: Runner.thisMacID),
                retrying: .whenTold
            ) { try await NetworkTransport.local(socketPath: socketPath) }
        )
        do {
            others = try PairedRunnerKeychain.all()
                .map { try Self.runner(for: $0) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch KeychainFailure.unsignedCopy {
            Self.logger.info("this copy isn't signed for a team, so it can't be paired with a runner")
        } catch {
            Self.logger.error("the paired runners couldn't be read")
            failure = String(localized: "The runners this Mac is paired with couldn’t be read from the keychain.")
        }
        thisMac.onConnect = { [outdated] in
            outdated.replaceIfNeeded()
        }
        socketWatcher = SocketWatcher(socketPath: socketPath) { [weak self] in
            guard let self, !thisMac.isConnected else {
                return
            }
            thisMac.retry()
        }
        watchForReturning()
    }

    /// Whether launchd starts this Mac's runner again, from this copy of the app.
    var canRestartThisMac: Bool {
        outdated.canRestart
    }

    func restartThisMac() {
        outdated.restart()
    }

    func runner(withID id: String) -> Runner? {
        all.first { $0.id == id }
    }

    /// Pairs with the runner that made a code, and connects to it.
    func pair(with code: PairingCode) async throws -> Runner {
        // Before the runner takes a device whose key could never be kept.
        _ = try PairedRunnerKeychain.all()
        let key = try PairedRunnerKeychain.makeKey()
        let name = Host.current().localizedName ?? String(localized: "Mac")
        let transport = try await NetworkTransport.network(addresses: code.addresses, keyHash: code.keyHash)
        let paired = try await Pairing.pair(
            with: code, as: NewDevice(name: name, kind: "app", platform: "macOS"),
            key: DeviceKey(publicKey: key.publicKey.x963Representation, sign: key.signer),
            client: Self.clientInfo, over: transport
        )
        let credential = PairedRunnerCredential(runner: paired, keyData: key.dataRepresentation)
        try PairedRunnerKeychain.save(credential)
        if let old = runner(withID: paired.keyHash) {
            letGo(of: old)
        }
        let runner = try Self.runner(for: credential)
        others.append(runner)
        return runner
    }

    func rename(_ runner: Runner, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return
        }
        runner.name = name
        var names = UserDefaults.standard.dictionary(forKey: Self.namesKey) ?? [:]
        names[runner.id] = name
        UserDefaults.standard.set(names, forKey: Self.namesKey)
    }

    /// Forgets a paired runner. Edits it never answered stay on this Mac, for when it's paired again.
    func forget(_ runner: Runner) throws {
        guard let paired = runner.paired else {
            return
        }
        try PairedRunnerKeychain.delete(paired)
        letGo(of: runner)
    }

    private func letGo(of runner: Runner) {
        // Nothing could be done in them any more.
        ProjectWindows.shared.closeAll(on: runner)
        runner.stop()
        others.removeAll { $0 === runner }
    }

    func retryAll() {
        for runner in all where !runner.isConnected {
            runner.retry()
        }
    }

    /// Waits until everything typed is on this Mac's disk or with its runner.
    func settle() async {
        for runner in all {
            await runner.client.settle()
        }
    }

    private static func runner(for credential: PairedRunnerCredential) throws -> Runner {
        let paired = credential.runner
        let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: credential.keyData)
        let names = UserDefaults.standard.dictionary(forKey: namesKey)
        return Runner(
            id: paired.keyHash, name: names?[paired.keyHash] as? String ?? paired.name, paired: paired,
            client: RunnerClient(
                client: clientInfo,
                identity: PairedIdentity(deviceID: paired.deviceID, keyHash: paired.keyHash, sign: key.signer),
                keptEdits: keptEdits(for: paired.keyHash),
                retrying: .doubling(from: .seconds(1), upTo: .seconds(300))
            ) { try await NetworkTransport.network(addresses: paired.addresses, keyHash: paired.keyHash) }
        )
    }

    private static func keptEdits(for id: String) -> URL {
        // A key hash is base64, which can have a slash in it.
        URL.applicationSupportDirectory
            .appending(path: "Transom/Edits waiting for a runner")
            .appending(path: id.replacing("/", with: "_"))
    }

    // Each of these can mean a runner is back, or that a connection died without saying so.
    private func watchForReturning() {
        watching.append(Task { [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification)
                .map({ _ in () }) {
                self?.checkOthers()
            }
        })
        watching.append(Task { [weak self, network] in
            for await _ in network.dropFirst() {
                self?.checkOthers()
            }
        })
    }

    private func checkOthers() {
        for runner in others {
            runner.retry()
        }
    }
}
#endif
