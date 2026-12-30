#if os(macOS)
import AppKit
import TransomCore

/// How the comparison is drawn, for one width and appearance.
struct ComparisonStyle {
    let font: EditorFont
    let theme: EditorTheme
    let width: CGFloat
    let numberWidth: CGFloat

    static let margin: CGFloat = 8

    init(font: EditorFont, theme: EditorTheme, width: CGFloat, lastLine: Int64) {
        self.font = font
        self.theme = theme
        self.width = width
        numberWidth = CGFloat(max(String(lastLine).count, 2)) * font.cellWidth + 2 * Self.margin
    }

    /// Mine is on the left, and theirs on the right.
    func side(isTheirs: Bool) -> (left: CGFloat, width: CGFloat) {
        let half = (width / 2).rounded(.down)
        return isTheirs ? (half, width - half) : (0, half)
    }

    var textWidth: CGFloat {
        max((width / 2).rounded(.down) - numberWidth - 2 * Self.margin, font.cellWidth * 4)
    }

    var textInset: CGFloat {
        numberWidth + Self.margin
    }

    func height(of text: NSAttributedString) -> CGFloat {
        let size = text.boundingRect(
            with: NSSize(width: textWidth, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin
        )
        return max((size.height / font.rowHeight).rounded(), 1) * font.rowHeight
    }

    func color(isTheirs: Bool) -> CGColor {
        isTheirs ? theme.added : theme.modified
    }

    /// Behind the part of a line that differs.
    func mark(isTheirs: Bool) -> CGColor? {
        color(isTheirs: isTheirs).copy(alpha: 0.28)
    }
}

/// Two lines beside each other.
final class ComparedLinesView: NSView {
    private let mine: ComparedLine?
    private let theirs: ComparedLine?
    private let style: ComparisonStyle
    private let choice: transom.ConflictChoice?
    private let isCurrent: Bool

    /// `choice` is nil for lines that are the same.
    init(
        mine: ComparedLine?, theirs: ComparedLine?, style: ComparisonStyle, choice: transom.ConflictChoice?,
        isCurrent: Bool
    ) {
        self.mine = mine
        self.theirs = theirs
        self.style = style
        self.choice = choice
        self.isCurrent = isCurrent
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(spoken)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var isFlipped: Bool {
        true
    }

    private var spoken: String {
        guard choice != nil else {
            return mine?.text.string ?? ""
        }
        let parts = [
            mine.map { String(localized: "Left, line \($0.number): \($0.text.string)") },
            theirs.map { String(localized: "Right, line \($0.number): \($0.text.string)") },
        ]
        return parts.compactMap(\.self).joined(separator: ". ")
    }

    override func draw(_: NSRect) {
        draw(mine, isTheirs: false, isKept: choice != .Theirs)
        draw(theirs, isTheirs: true, isKept: choice != .Mine)
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        let half = style.side(isTheirs: true).left
        context.setFillColor(style.theme.guide)
        context.fill(CGRect(x: half - 1, y: 0, width: 1, height: bounds.height))
        if isCurrent {
            context.setFillColor(style.theme.cursor)
            context.fill(CGRect(x: 0, y: 0, width: 3, height: bounds.height))
        }
    }

    private func draw(_ line: ComparedLine?, isTheirs: Bool, isKept: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        let side = style.side(isTheirs: isTheirs)
        let area = CGRect(x: side.left, y: 0, width: side.width, height: bounds.height)
        context.setFillColor(style.theme.gutter)
        context.fill(CGRect(x: side.left, y: 0, width: style.numberWidth, height: bounds.height))
        guard let line else {
            return
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: area)
        if choice != nil, isKept {
            let color = style.color(isTheirs: isTheirs)
            context.setFillColor(color.copy(alpha: 0.14) ?? color)
            context.fill(area)
        }
        // What's left out can still be read.
        context.setAlpha(isKept ? 1 : 0.4)
        // As the line itself is, so the two are level.
        let paragraphs = NSMutableParagraphStyle()
        paragraphs.alignment = .right
        paragraphs.minimumLineHeight = style.font.rowHeight
        paragraphs.maximumLineHeight = style.font.rowHeight
        let number = NSAttributedString(string: String(line.number), attributes: [
            .font: style.font.font as NSFont, .foregroundColor: NSColor(cgColor: style.theme.gray) ?? .gray,
            .paragraphStyle: paragraphs,
        ])
        number.draw(with: NSRect(
            x: side.left, y: 0, width: style.numberWidth - ComparisonStyle.margin, height: style.font.rowHeight
        ), options: .usesLineFragmentOrigin)
        line.text.draw(
            with: NSRect(x: side.left + style.textInset, y: 0, width: style.textWidth, height: bounds.height),
            options: .usesLineFragmentOrigin
        )
    }
}

/// Above a change's lines: which one it is, and the choice between its versions.
final class ComparedChangeView: NSView {
    private static let commands = ["chooseMine", "chooseBoth", "chooseTheirs"]
    private static let choices: [transom.ConflictChoice] = [.Mine, .Both, .Theirs]

    private let onChoose: (Command) -> Void
    private let control = NSSegmentedControl()

    init(
        _ title: String, names: (mine: String, theirs: String), choice: transom.ConflictChoice, canKeepBoth: Bool,
        isCurrent: Bool, onChoose: @escaping (Command) -> Void
    ) {
        self.onChoose = onChoose
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: isCurrent ? .semibold : .regular)
        label.textColor = isCurrent ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.segmentCount = Self.commands.count
        control.trackingMode = .selectOne
        control.controlSize = .small
        control.refusesFirstResponder = true
        for (index, name) in [names.mine, String(localized: "Both"), names.theirs].enumerated() {
            control.setLabel(name, forSegment: index)
        }
        control.setEnabled(canKeepBoth, forSegment: 1)
        control.selectedSegment = Self.choices.firstIndex(of: choice) ?? -1
        control.target = self
        control.action = #selector(chosen)
        control.setAccessibilityLabel(String(localized: "Version to keep for \(title)"))
        let stack = NSStackView()
        stack.setViews([label], in: .leading)
        stack.setViews([control], in: .trailing)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        stack.autoresizingMask = [.width, .height]
        addSubview(stack)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    @objc private func chosen() {
        if Self.commands.indices.contains(control.selectedSegment),
           let command = Command.withID(Self.commands[control.selectedSegment]) {
            onChoose(command)
        }
    }
}

/// Stands for lines that aren't listed, and shows more of them when there's a way to.
final class HiddenLinesView: NSView {
    private let onShow: (() -> Void)?

    init(_ title: String, onShow: (() -> Void)?) {
        self.onShow = onShow
        super.init(frame: .zero)
        let button = NSButton(title: title, target: self, action: #selector(clicked))
        button.isBordered = false
        button.isEnabled = onShow != nil
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.contentTintColor = .secondaryLabelColor
        button.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.refusesFirstResponder = true
        button.toolTip = onShow == nil ? nil : String(localized: "Show more of these lines")
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: centerXAnchor),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    @objc private func clicked() {
        onShow?()
    }
}
#endif
