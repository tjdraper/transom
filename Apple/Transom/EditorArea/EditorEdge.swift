#if os(macOS)
import AppKit

/// Where a tab goes when it's dropped by a side of an editor.
enum EditorEdge: CaseIterable {
    case left, right, top, bottom

    var isSideBySide: Bool {
        self == .left || self == .right
    }

    var isAfter: Bool {
        self == .right || self == .bottom
    }

    /// The side a point is near, or nil in the middle.
    static func near(_ point: NSPoint, in rect: NSRect) -> EditorEdge? {
        guard rect.contains(point) else {
            return nil
        }
        let nearness = 0.25
        let x = (point.x - rect.minX) / rect.width
        let y = (point.y - rect.minY) / rect.height
        let distances: [(EditorEdge, CGFloat)] = [(.left, x), (.right, 1 - x), (.top, y), (.bottom, 1 - y)]
        return distances.filter { $0.1 < nearness }.min { $0.1 < $1.1 }?.0
    }

    /// That side's half, counting from the top.
    func half(of rect: NSRect) -> NSRect {
        let (first, second) = isSideBySide
            ? rect.divided(atDistance: rect.width / 2, from: .minXEdge)
            : rect.divided(atDistance: rect.height / 2, from: .minYEdge)
        return isAfter ? second : first
    }
}

/// Shows where a dragged tab would go.
final class EditorDropMark: NSView {
    var edge: EditorEdge?

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
        layer?.borderWidth = 1
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}
#endif
