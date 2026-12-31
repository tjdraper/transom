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

    /// How many parts at the start give way to the menu for them, so that the rest fit whole. The last one
    /// always stays.
    static func hiddenCount(_ widths: [CGFloat], in room: CGFloat, spacing: CGFloat, menuWidth: CGFloat) -> Int {
        var needed = widths.reduce(0, +) + spacing * CGFloat(max(widths.count - 1, 0))
        guard needed > room else {
            return 0
        }
        needed += menuWidth + spacing
        for (index, width) in widths.dropLast().enumerated() {
            needed -= width + spacing
            if needed <= room {
                return index + 1
            }
        }
        return max(widths.count - 1, 0)
    }
}
#endif
