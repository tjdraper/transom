#if os(macOS)
import AppKit

/// The commands about how files look, which are the same for every one.
extension Command {
    static let display = [
        option(.wrapLines, String(localized: "Wrap Lines"), startsGroup: true),
        option(.lineNumbers, String(localized: "Line Numbers")),
        option(.currentLine, String(localized: "Highlight Current Line")),
        option(.indentGuides, String(localized: "Indent Guides")),
        option(.ruler, String(localized: "Ruler")),
        option(.breadcrumbs, String(localized: "Breadcrumbs")),
    ] + DisplaySettings.Invisibles.allCases.map { choice in
        Command(
            id: "invisibles.\(choice.rawValue)", title: choice.title, place: .view,
            action: #selector(AppDelegate.showInvisibles(_:)), submenu: .invisibles, value: choice.rawValue
        )
    }

    private static func option(
        _ option: DisplaySettings.Option, _ title: String, startsGroup: Bool = false
    ) -> Command {
        Command(
            id: "display.\(option.rawValue)", title: title, place: .view,
            action: #selector(AppDelegate.toggleDisplay(_:)), value: option.rawValue, startsGroup: startsGroup
        )
    }
}

private extension DisplaySettings.Invisibles {
    var title: String {
        switch self {
        case .always: String(localized: "Always")
        case .selection: String(localized: "In Selections")
        case .never: String(localized: "Never")
        }
    }
}

extension AppDelegate {
    @objc func toggleDisplay(_ sender: NSMenuItem) {
        if let option = (sender.representedObject as? String).flatMap(DisplaySettings.Option.init) {
            changeDisplay { $0[option].toggle() }
        }
    }

    @objc func showInvisibles(_ sender: NSMenuItem) {
        if let choice = (sender.representedObject as? String).flatMap(DisplaySettings.Invisibles.init) {
            changeDisplay { $0.invisibles = choice }
        }
    }

    func isChosen(_ item: NSMenuItem) -> Bool {
        let display = Settings.shared.display
        guard let value = item.representedObject as? String else {
            return false
        }
        return DisplaySettings.Option(rawValue: value).map { display[$0] } ?? (display.invisibles.rawValue == value)
    }

    private func changeDisplay(_ change: (inout DisplaySettings) -> Void) {
        do {
            try Settings.shared.changeDisplay(change)
        } catch is SettingsFile.Unreadable {
            FailureAlert.show(
                String(localized: "This choice lasts until you quit Transom"),
                String(localized: """
                It can’t be kept, because settings.json isn’t valid JSON. Transom leaves the file as it is, \
                so you can correct it.
                """),
                over: NSApp.keyWindow
            )
        } catch {
            FailureAlert.show(
                String(localized: "This choice lasts until you quit Transom"), error.localizedDescription,
                over: NSApp.keyWindow
            )
        }
    }
}
#endif
