#if os(macOS)
import AppKit
import Observation
import os

/// Puts the `transom` command that's in this app on every shell's PATH, as a link in /usr/local/bin. Only an
/// administrator can write there, so macOS asks for a password.
@Observable
final class CommandLineTool {
    static let shared = CommandLineTool()

    private static let logger = Logger(subsystem: "transom.app", category: "command")
    private static let link = "/usr/local/bin/transom"
    /// What AppleScript says when someone cancels the password.
    private static let cancelled = -128

    /// What's at the link's place now.
    enum Place: Equatable {
        case empty
        case linked(target: String)
        /// Something that isn't a link, which is never replaced.
        case taken

        static func at(_ path: String) -> Place {
            if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
                return .linked(target: target)
            }
            return FileManager.default.fileExists(atPath: path) ? .taken : .empty
        }
    }

    private(set) var isInstalled = false

    private init() {
        refresh()
    }

    private var command: String {
        Bundle.main.bundleURL.appending(path: "Contents/Helpers/transom").path(percentEncoded: false)
    }

    func refresh() {
        isInstalled = Place.at(Self.link) == .linked(target: command)
    }

    func install() {
        let title = String(localized: "The transom command wasn’t installed")
        // macOS runs an app that was never moved from its download from a folder that's gone later.
        guard !command.contains("/AppTranslocation/") else {
            FailureAlert.show(title, String(localized: "Move Transom to the Applications folder first."))
            return
        }
        guard Self.canReplace(Place.at(Self.link)) else {
            FailureAlert.show(title, String(localized: """
            Something else is at \(Self.link) already. Move it away first, if you don’t need it.
            """))
            return
        }
        var error: NSDictionary?
        NSAppleScript(source: Self.script(linking: command, at: Self.link))?.executeAndReturnError(&error)
        refresh()
        if let error, error[NSAppleScript.errorNumber] as? Int != Self.cancelled {
            Self.logger.error("the transom command couldn't be installed")
            FailureAlert.show(title, error[NSAppleScript.errorMessage] as? String ?? "")
        }
    }

    /// Only an earlier link to a copy of Transom, or nothing.
    static func canReplace(_ place: Place) -> Bool {
        switch place {
        case .empty: true
        case let .linked(target): target.hasSuffix("/Contents/Helpers/transom")
        case .taken: false
        }
    }

    static func script(linking command: String, at link: String) -> String {
        let shell = "mkdir -p \(quoted(link.parentPath)) && ln -sfn \(quoted(command)) \(quoted(link))"
        let escaped = shell.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    private static func quoted(_ text: String) -> String {
        "'" + text.replacing("'", with: "'\\''") + "'"
    }
}
#endif
