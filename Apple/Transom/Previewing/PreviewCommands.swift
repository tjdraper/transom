#if os(macOS)
import AppKit

/// What a tab shows of a file that's a drawing written as code.
enum PreviewMode: String, Codable, CaseIterable {
    case code, both, preview
}

extension Command {
    static let previews = PreviewMode.allCases.map { mode in
        Command(
            id: "show.\(mode.rawValue)", title: mode.title, place: .view,
            action: #selector(EditorWindowController.showPreview(_:)), submenu: .preview, value: mode.rawValue
        )
    }
}

private extension PreviewMode {
    var title: String {
        switch self {
        case .code: String(localized: "Show Code")
        case .both: String(localized: "Show Code and Preview")
        case .preview: String(localized: "Show Preview")
        }
    }

    var symbol: String {
        switch self {
        case .code: "chevron.left.forwardslash.chevron.right"
        case .both: "rectangle.split.2x1"
        case .preview: "eye"
        }
    }
}

extension EditorWindowController {
    /// Whether a command about what a tab shows can run, or nil when it's about something else.
    func canView(_ item: NSMenuItem, _ tab: FileTab?) -> Bool? {
        switch item.action {
        case let action? where Self.zooming.contains(action):
            return tab?.zoomable != nil
        case #selector(showPreview(_:)):
            let isPossible = tab?.canPreview == true
            item.state = isPossible && tab?.previewMode.rawValue == item.representedObject as? String ? .on : .off
            return isPossible
        case #selector(goToLine(_:)) where tab?.previewMode == .preview:
            return false
        default:
            return nil
        }
    }

    @objc func showPreview(_ sender: NSMenuItem) {
        if let mode = (sender.representedObject as? String).flatMap(PreviewMode.init) {
            area.front?.show(mode)
        }
    }
}

/// The same choice as a button, beside the breadcrumbs.
final class PreviewSwitch: NSSegmentedControl {
    init() {
        super.init(frame: .zero)
        segmentCount = PreviewMode.allCases.count
        trackingMode = .selectOne
        controlSize = .small
        segmentStyle = .automatic
        refusesFirstResponder = true
        for (index, mode) in PreviewMode.allCases.enumerated() {
            setImage(NSImage(systemSymbolName: mode.symbol, accessibilityDescription: mode.title), forSegment: index)
            setToolTip(mode.title, forSegment: index)
        }
        setAccessibilityLabel(String(localized: "Code or preview"))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// Takes no room for a file there's no preview of.
    func show(_ tab: FileTab) {
        isHidden = !tab.canPreview
        selectedSegment = PreviewMode.allCases.firstIndex(of: tab.previewMode) ?? 0
    }

    var command: Command? {
        PreviewMode.allCases.indices.contains(selectedSegment)
            ? Command.withID("show.\(PreviewMode.allCases[selectedSegment].rawValue)") : nil
    }
}
#endif
