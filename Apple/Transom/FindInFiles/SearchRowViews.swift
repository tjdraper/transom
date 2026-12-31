#if os(macOS)
import AppKit
import TransomKit

/// A file with matches: how many there are, and whether they're to be replaced.
final class SearchedFileCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SearchedFileCell")

    var onExpand: (() -> Void)?
    var onChoose: (() -> Void)?
    private let arrow = NSButton()
    private let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private var file: SearchedFile?

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        arrow.setButtonType(.pushOnPushOff)
        arrow.bezelStyle = .disclosure
        arrow.title = ""
        arrow.refusesFirstResponder = true
        arrow.target = self
        arrow.action = #selector(arrowClicked)
        arrow.setAccessibilityLabel(String(localized: "Show matches"))
        check.allowsMixedState = true
        check.refusesFirstResponder = true
        check.target = self
        check.action = #selector(checkClicked)
        check.setAccessibilityLabel(String(localized: "Replace in this file"))
        icon.contentTintColor = .secondaryLabelColor
        name.lineBreakMode = .byTruncatingMiddle
        name.maximumNumberOfLines = 1
        textField = name
        fill(with: [arrow, check, icon, name])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { showName() }
    }

    func show(_ file: SearchedFile, isReplacing: Bool) {
        self.file = file
        arrow.state = file.isExpanded ? .on : .off
        check.isHidden = !isReplacing
        check.state = file.isChosen.map { $0 ? .on : .off } ?? .mixed
        icon.image = NSImage(systemSymbolName: FileSymbol.name(for: file.path), accessibilityDescription: nil)
        toolTip = file.relativePath
        showName()
    }

    private func showName() {
        guard let file else {
            return
        }
        let isEmphasized = backgroundStyle == .emphasized
        let plain: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .labelColor
        let faint: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor
        icon.contentTintColor = faint
        let size = NSFont.smallSystemFontSize + 1
        let shown = NSMutableAttributedString(string: file.path.lastPathComponent, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: plain,
        ])
        let folder = file.relativePath.parentPath
        let details = (folder == "/" ? "" : "  \(folder)") + "  \(file.matches.count.formatted())"
        shown.append(NSAttributedString(string: details, attributes: [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: faint,
        ]))
        name.attributedStringValue = shown
        name.setAccessibilityLabel(
            String(localized: "\(file.relativePath), \(file.matches.count) matches")
        )
    }

    @objc private func arrowClicked() {
        onExpand?()
    }

    @objc private func checkClicked() {
        onChoose?()
    }
}

/// A match, in its line, and what would take its place.
final class SearchMatchCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SearchMatchCell")
    private static let indent: CGFloat = 36

    var onChoose: (() -> Void)?
    private let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let line = NSTextField(labelWithString: "")
    private var match: SearchMatch?
    private var isReplacing = false

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        check.refusesFirstResponder = true
        check.target = self
        check.action = #selector(checkClicked)
        check.setAccessibilityLabel(String(localized: "Replace this match"))
        line.lineBreakMode = .byTruncatingTail
        line.maximumNumberOfLines = 1
        textField = line
        fill(with: [check, line], indent: Self.indent)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { showLine() }
    }

    func show(_ match: SearchMatch, isReplacing: Bool) {
        self.match = match
        self.isReplacing = isReplacing
        check.isHidden = !isReplacing
        check.state = match.isChosen ? .on : .off
        showLine()
    }

    private func showLine() {
        if let match {
            line.attributedStringValue = SearchLine(match.now).text(
                replacing: isReplacing && match.isChosen, isEmphasized: backgroundStyle == .emphasized
            )
        }
    }

    @objc private func checkClicked() {
        onChoose?()
    }
}

private extension NSTableCellView {
    func fill(with views: [NSView], indent: CGFloat = 0) {
        let stack = NSStackView(views: views)
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        views.last?.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        views.last?.setContentHuggingPriority(.init(1), for: .horizontal)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: indent + 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
}

/// A match's line in the parts before it, of it, and after it.
struct SearchLine: Equatable {
    /// Enough of what's before the match to show where it is, without pushing it out of a narrow list.
    private static let mostBefore = 30

    let number: Int64
    let before: String
    let found: String
    let after: String
    let replacement: String?

    init(_ match: TextMatch) {
        let bytes = Array(match.text.utf8)
        let start = min(max((match.start - match.lineStart).bytes, 0), bytes.count)
        let end = min(max((match.end - match.lineStart).bytes, start), bytes.count)
        func text(_ range: Range<Int>) -> String {
            String(bytes: bytes[range], encoding: .utf8) ?? ""
        }
        number = match.line + 1
        let lead = text(0 ..< start).drop(while: \.isWhitespace)
        before = lead.count > Self.mostBefore ? "…" + lead.suffix(Self.mostBefore) : String(lead)
        found = text(start ..< end)
        after = text(end ..< bytes.count)
        replacement = match.replacement
    }

    func text(replacing isReplacing: Bool, isEmphasized: Bool) -> NSAttributedString {
        let size = NSFont.smallSystemFontSize
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let plain: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .labelColor
        let faint: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor
        let shown = NSMutableAttributedString()
        func add(_ text: String, _ color: NSColor, _ more: [NSAttributedString.Key: Any] = [:]) {
            let attributes = [.font: font, .foregroundColor: color].merging(more) { $1 }
            shown.append(NSAttributedString(string: text.shownOnOneLine, attributes: attributes))
        }
        add("\(number)  ", faint)
        add(before, plain)
        let bold = NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        if isReplacing, let replacement {
            add(found, isEmphasized ? plain : .systemRed, [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
            ])
            add(replacement, isEmphasized ? plain : .systemGreen, [.font: bold])
        } else {
            var marked: [NSAttributedString.Key: Any] = [.font: bold]
            if !isEmphasized {
                marked[.backgroundColor] = NSColor.systemYellow.withAlphaComponent(0.3)
            }
            add(found, plain, marked)
        }
        add(after, plain)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        shown.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: shown.length))
        return shown
    }
}

private extension String {
    /// With a sign for each new line, since a row has only one.
    var shownOnOneLine: String {
        replacing("\r\n", with: "⏎").replacing("\n", with: "⏎").replacing("\t", with: " ")
    }
}
#endif
