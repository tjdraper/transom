#if os(macOS)
import AppKit

/// What a tab shows of a file that's a drawing written as code.
enum PreviewMode: String, Codable, CaseIterable {
    case code, both, preview
    /// Only for Markdown.
    case editing

    var hasCode: Bool {
        self == .code || self == .both
    }
}

private extension PreviewMode {
    var title: String {
        switch self {
        case .code: String(localized: "Show Code")
        case .both: String(localized: "Show Code and Preview")
        case .preview: String(localized: "Show Preview")
        case .editing: String(localized: "Edit in Preview")
        }
    }

    var symbol: String {
        switch self {
        case .code: "chevron.left.forwardslash.chevron.right"
        case .both: "rectangle.split.2x1"
        case .preview: "eye"
        case .editing: "square.and.pencil"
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
            let mode = (item.representedObject as? String).flatMap(PreviewMode.init)
            let isPossible = mode.map { tab?.previewModes.contains($0) == true } ?? false
            item.state = isPossible && tab?.previewMode == mode ? .on : .off
            return isPossible
        case #selector(goToLine(_:)) where tab?.previewMode.hasCode == false:
            return false
        default:
            return nil
        }
    }

    @objc func showPreview(_ sender: NSMenuItem) {
        if let mode = (sender.representedObject as? String).flatMap(PreviewMode.init) {
            front?.show(mode)
        }
    }
}

/// The same choice as a button, beside the breadcrumbs.
final class PreviewSwitch: NSSegmentedControl {
    init() {
        super.init(frame: .zero)
        trackingMode = .selectOne
        controlSize = .small
        segmentStyle = .automatic
        refusesFirstResponder = true
        setAccessibilityLabel(String(localized: "Code or preview"))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private var modes: [PreviewMode] = [] {
        didSet {
            guard modes != oldValue else {
                return
            }
            segmentCount = modes.count
            for (index, mode) in modes.enumerated() {
                let image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: mode.title)
                setImage(image, forSegment: index)
                setToolTip(mode.title, forSegment: index)
            }
        }
    }

    /// Takes no room for a file there's no preview of.
    func show(_ tab: FileTab) {
        isHidden = !tab.canPreview
        modes = tab.previewModes
        selectedSegment = modes.firstIndex(of: tab.previewMode) ?? 0
    }

    var command: Command? {
        modes.indices.contains(selectedSegment)
            ? Command.withID("show.\(modes[selectedSegment].rawValue)") : nil
    }
}
#endif
