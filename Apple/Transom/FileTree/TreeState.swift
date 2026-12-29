#if os(macOS)
import Foundation

/// How a window's file tree was left.
struct TreeState: Codable, Equatable {
    var expanded: [String] = []
    var selected: String?
    var width: Double = 240
    var isCollapsed = false
}
#endif
