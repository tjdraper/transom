#if os(macOS)
import CoreGraphics
import Foundation

/// The fonts for code, in the order they're preferred.
struct FontSettings: Equatable {
    /// One font, with what looks right in it.
    struct Choice: Equatable {
        static let sizes: ClosedRange<CGFloat> = 6 ... 72
        /// How many times the font's own height a row is.
        static let lineSpacings: ClosedRange<CGFloat> = 1 ... 3

        /// The name of its family. The system's own font has none.
        var name: String?
        var size: CGFloat = 13
        var lineSpacing: CGFloat = 1.25
        var hasLigatures = false
        /// All that the file has for it, some of which may be from a later version.
        fileprivate var written: NSDictionary = [:]
    }

    /// Those that were added. A device uses the first one it has.
    var chosen: [Choice] = []
    /// The system's monospaced font, for when it has none of them.
    var system = Choice()

    /// Changes the font at an index, or the system's when it's nil.
    mutating func change(_ index: Int?, _ change: (inout Choice) -> Void) {
        if let index {
            change(&chosen[index])
        } else {
            change(&system)
        }
    }
}

extension FontSettings.Choice {
    private static let lineSpacingStep: CGFloat = 0.1

    mutating func changeSize(by points: CGFloat) {
        size = min(max(size + points, Self.sizes.lowerBound), Self.sizes.upperBound)
    }

    /// Goes to the next whole step, up or down.
    mutating func stepLineSpacing(isUp: Bool) {
        // Without the margin, a value that's on a step already could count as just short of it.
        let steps = lineSpacing / Self.lineSpacingStep
        let next = isUp ? (steps + 0.01).rounded(.down) + 1 : (steps - 0.01).rounded(.up) - 1
        let spacing = (next * Self.lineSpacingStep * 100).rounded() / 100
        lineSpacing = min(max(spacing, Self.lineSpacings.lowerBound), Self.lineSpacings.upperBound)
    }
}

extension FontSettings {
    private static let chosenName = "fonts"
    private static let systemName = "systemFont"

    init(_ values: [String: Any]) {
        chosen = (values[Self.chosenName] as? [[String: Any]] ?? []).map { Choice($0) }.filter { $0.name != nil }
        system = Choice(values[Self.systemName] as? [String: Any] ?? [:])
        system.name = nil
    }

    func changes(since before: FontSettings) -> [String: Any] {
        var changes: [String: Any] = [:]
        if chosen != before.chosen {
            changes[Self.chosenName] = chosen.map(\.values)
        }
        if system != before.system {
            changes[Self.systemName] = system.values
        }
        return changes
    }
}

private extension FontSettings.Choice {
    enum Key {
        static let name = "name"
        static let size = "size"
        static let lineSpacing = "lineSpacing"
        static let ligatures = "ligatures"
    }

    /// A value that's missing, or isn't one, is as it is at first.
    init(_ values: [String: Any]) {
        written = values as NSDictionary
        name = values[Key.name] as? String
        if let size = values[Key.size] as? Double, Self.sizes.contains(size) {
            self.size = size
        }
        if let lineSpacing = values[Key.lineSpacing] as? Double, Self.lineSpacings.contains(lineSpacing) {
            self.lineSpacing = lineSpacing
        }
        hasLigatures = values[Key.ligatures] as? Bool ?? hasLigatures
    }

    var values: [String: Any] {
        var values = written as? [String: Any] ?? [:]
        values[Key.name] = name
        values[Key.size] = Self.plain(size)
        values[Key.lineSpacing] = Self.plain(lineSpacing)
        values[Key.ligatures] = hasLigatures
        return values
    }

    /// Written as `1.6`, and not as the nearest that a computer has to it.
    static func plain(_ value: CGFloat) -> NSDecimalNumber {
        NSDecimalNumber(string: String(Double(value)))
    }
}
#endif
