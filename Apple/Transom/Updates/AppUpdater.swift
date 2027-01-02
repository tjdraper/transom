#if os(macOS)
import AppKit
import Observation
import os
import Sparkle

/// Updates the app with Sparkle, which looks for a newer release once a day and shows its own windows. The runner
/// that's in the app is an older one until it's restarted, which `OutdatedRunner` does when the new app opens.
@Observable
final class AppUpdater {
    private static let logger = Logger(subsystem: "transom.app", category: "updates")

    /// Nil in a copy that doesn't update itself.
    @ObservationIgnored private let controller: SPUStandardUpdaterController?

    init() {
        #if DEBUG
        controller = nil
        #else
        controller = Self.hasFeed(Bundle.main.infoDictionary ?? [:])
            ? SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil) : nil
        #endif
    }

    var updatesItself: Bool {
        controller != nil
    }

    var canCheck: Bool {
        controller?.updater.canCheckForUpdates ?? false
    }

    /// Sparkle keeps it on this Mac, and never in the settings folder, since each Mac has its own copy of the app.
    var checksByItself: Bool {
        get {
            access(keyPath: \.checksByItself)
            return controller?.updater.automaticallyChecksForUpdates ?? false
        }
        set {
            withMutation(keyPath: \.checksByItself) {
                controller?.updater.automaticallyChecksForUpdates = newValue
            }
        }
    }

    func start() {
        guard let controller else {
            Self.logger.info("this copy doesn't update itself")
            return
        }
        controller.startUpdater()
    }

    func check() {
        controller?.checkForUpdates(nil)
    }

    /// Whoever builds a copy without the signing settings for updates replaces it themselves.
    static func hasFeed(_ info: [String: Any]) -> Bool {
        let key = info["SUPublicEDKey"] as? String ?? ""
        let feed = (info["SUFeedURL"] as? String).flatMap(URL.init(string:))
        return !key.isEmpty && feed?.host()?.isEmpty == false
    }
}
#endif
