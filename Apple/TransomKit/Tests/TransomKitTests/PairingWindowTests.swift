import Foundation
import Testing
@testable import TransomKit

struct PairingWindowTests {
    private let steps = Result { try SharedFixtures.exchange("03-pairing").steps }

    private func sent(_ method: String) throws -> [JSONValue] {
        try steps.get().compactMap(\.client).filter { $0.members["method"] == .string(method) }
            .compactMap { $0.members["params"] }
    }

    /// The runner's results that have a field with this name.
    private func results(with name: String) throws -> [JSONValue] {
        try steps.get().compactMap { $0.runner?.members["result"] }.filter { $0.members[name] != nil }
    }

    @Test func aRunnerIsSetUpAsTheSpecHasIt() throws {
        // Act and assert. What's read and written again is the same.
        for params in try sent("runner/setListeners") {
            #expect(try JSONValue(encoding: params.decode(as: SetListeners.self)) == params)
        }
        for params in try sent("pairing/open") {
            #expect(try JSONValue(encoding: params.decode(as: OpenPairing.self)) == params)
        }
        for params in try sent("devices/revoke") {
            #expect(try JSONValue(encoding: params.decode(as: RevokeDevice.self)) == params)
        }
        let opened = try #require(try results(with: "code").first).decode(as: OpenPairingResult.self)
        #expect(try PairingCode(text: opened.code).expiresAt == Date(fromRunner: opened.expiresAt))
        let devices = try #require(try results(with: "devices").first).decode(as: PairedDeviceList.self).devices
        #expect(devices.map(\.id) == ["d_laptop"] && devices.first?.isCurrent == true)
    }

    @Test func aRunnersStatusIsReadAsTheSpecHasIt() throws {
        // Arrange
        let results = try SharedFixtures.clientExchangeNames()
            .flatMap { try SharedFixtures.exchange($0).steps }
            .compactMap { $0.runner?.members["result"] }
            .filter { $0.members["listeners"] != nil }

        // Act and assert
        #expect(!results.isEmpty)
        for result in results {
            #expect(try JSONValue(encoding: result.decode(as: RunnerStatus.self)) == result)
        }
    }

    @Test func whoeverOpenedTheWindowHearsOfTheDevice() async throws {
        // Arrange
        let said = try #require(try steps.get().compactMap(\.runner).first { message in
            message.members["method"] == .string("pairing/completed")
        }?.members["params"])
        let runner = FakeRunner(text: "")
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), retrying: .whenTold
        ) { runner.connect() }
        await client.start()

        // Act
        var heard: PairingCompleted?
        for await event in client.events {
            if case .state(.connected) = event {
                try runner.tell("pairing/completed", said)
            } else if case let .paired(pairing) = event {
                heard = pairing
                break
            }
        }

        // Assert
        #expect(heard?.device.name == "Laptop" && heard?.pairingId == "pw_1")
        await client.stop()
    }
}
