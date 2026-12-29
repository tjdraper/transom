#if os(macOS)
import AppKit

@main
enum MacApp {
    // The application doesn't keep its delegate.
    private static let delegate = AppDelegate()

    static func main() {
        let application = NSApplication.shared
        // The tests run inside the app, and must never reach a real runner or the real keychain.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            application.setActivationPolicy(.prohibited)
            application.run()
            return
        }
        application.delegate = delegate
        application.run()
    }
}
#endif
