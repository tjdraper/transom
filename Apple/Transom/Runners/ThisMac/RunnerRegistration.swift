#if os(macOS)
import Foundation
import Observation
import os
import ServiceManagement

/// The runner this app carries, registered with launchd so it runs as the user from login on.
@Observable
final class RunnerRegistration {
    enum State {
        case disabled
        case waitingForApproval
        case enabled
        case missingFromApp
        /// macOS ties the runner to the copy of the app that registered it, and gives one started
        /// from Xcode the wrong permissions.
        case debugBuild
    }

    private static let logger = Logger(subsystem: "transom.app", category: "runner")
    /// `Scripts/bundle-runner.sh` puts it in the app.
    private static let agentName = "transom-runner.plist"

    private(set) var state = State.disabled
    private(set) var failure: String?
    private let service = SMAppService.agent(plistName: agentName)

    init() {
        refresh()
    }

    /// The system doesn't say when someone allows the runner in System Settings, so this is called
    /// whenever they come back to the app.
    func refresh() {
        #if DEBUG
        state = .debugBuild
        #else
        state = switch service.status {
        case .enabled: .enabled
        case .requiresApproval: .waitingForApproval
        case .notRegistered: .disabled
        // Also what it says of one that was never registered.
        case .notFound: Self.isInApp ? .disabled : .missingFromApp
        @unknown default: .disabled
        }
        #endif
    }

    func turnOn() {
        failure = nil
        do {
            try service.register()
            Self.logger.info("registered the runner")
        } catch where service.status != .requiresApproval {
            Self.logger.error("registering the runner failed: \((error as NSError).code, privacy: .public)")
            failure = error.localizedDescription
        } catch {
            Self.logger.info("registered the runner, which waits for approval")
        }
        refresh()
        if state == .waitingForApproval {
            openLoginItems()
        }
    }

    func turnOff() async {
        failure = nil
        do {
            try await service.unregister()
            Self.logger.info("unregistered the runner")
        } catch {
            Self.logger.error("unregistering the runner failed: \((error as NSError).code, privacy: .public)")
            failure = error.localizedDescription
        }
        refresh()
    }

    func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static var isInApp: Bool {
        let agent = Bundle.main.bundleURL.appending(path: "Contents/Library/LaunchAgents/\(agentName)")
        return FileManager.default.fileExists(atPath: agent.path(percentEncoded: false))
    }
}
#endif
