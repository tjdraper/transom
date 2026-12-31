#if os(macOS)
import AppKit

/// The thin lines between file tabs. They stay in place while tabs move past them, as the system's do.
final class FileTabLines: NSView {
    private static let lineSize = NSSize(width: 1, height: 16)

    private var lines: [FileTabLine] = []

    func lay(out tabCount: Int, tabWidth: CGFloat) {
        let count = max(tabCount - 1, 0)
        while lines.count > count {
            lines.removeLast().removeFromSuperview()
        }
        while lines.count < count {
            let line = FileTabLine()
            addSubview(line)
            lines.append(line)
        }
        for (index, line) in lines.enumerated() {
            line.frame = NSRect(
                origin: NSPoint(
                    x: CGFloat(index + 1) * tabWidth - Self.lineSize.width / 2,
                    y: (bounds.height - Self.lineSize.height) / 2
                ),
                size: Self.lineSize
            )
        }
    }

    /// `standsOut` says for each place whether it's the tab in front, the one under the pointer, or where one
    /// being dragged would go. None of those has a line beside it.
    func show(between standsOut: [Bool]) {
        for (index, line) in lines.enumerated() where standsOut.indices.contains(index + 1) {
            line.isHidden = standsOut[index] || standsOut[index + 1]
        }
    }
}

private final class FileTabLine: NSView {
    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.separatorColor.cgColor
    }
}
#endif
