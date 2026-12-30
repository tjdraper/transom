#if os(macOS)
import Foundation

/// A part of a file's path: a folder it's in, or the file itself.
struct Breadcrumb: Equatable {
    let name: String
    let path: String

    /// From the project's folder to the file. A file outside the project has its whole path.
    static func parts(of file: String, inProject name: String, at root: String) -> [Breadcrumb] {
        let isInside = file.isInside(root)
        var parts = [Breadcrumb(name: isInside ? name : "/", path: isInside ? root : "/")]
        for name in file.relative(to: isInside ? root : "/").split(separator: "/") {
            let name = String(name)
            parts.append(Breadcrumb(name: name, path: parts[parts.count - 1].path.appendingPathComponent(name)))
        }
        return parts
    }

    /// How wide each part is when there isn't room for them all: the ones in the middle give way first, then
    /// the first one, and the last one only at the end.
    static func widths(_ natural: [CGFloat], in room: CGFloat, smallest: CGFloat) -> [CGFloat] {
        guard natural.count > 1 else {
            return natural.map { min($0, max(room, smallest)) }
        }
        let last = natural.count - 1
        let middle = CGFloat(last) / 2
        let inner = (1 ..< last).sorted { abs(CGFloat($0) - middle) < abs(CGFloat($1) - middle) }
        var widths = natural
        var excess = natural.reduce(0, +) - room
        for index in inner + [0, last] where excess > 0 {
            let cut = min(excess, max(widths[index] - smallest, 0))
            widths[index] -= cut
            excess -= cut
        }
        return widths
    }
}
#endif
