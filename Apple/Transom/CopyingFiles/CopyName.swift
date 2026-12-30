#if os(macOS)
import Foundation
import TransomKit

/// What a copy is called when its own name is taken.
nonisolated enum CopyName {
    /// How many there can be of one thing.
    static let numbers = 100

    static var allTaken: RunnerError {
        RunnerError(code: .alreadyExists, message: String(localized: "There are too many copies already."))
    }

    static func name(for name: String, number: Int) -> String {
        let fileExtension = (name as NSString).pathExtension
        let stem = fileExtension.isEmpty || name.hasPrefix(".") ? name : (name as NSString).deletingPathExtension
        let suffix = stem == name ? "" : "." + fileExtension
        return stem + (number == 1 ? " copy" : " copy \(number)") + suffix
    }
}
#endif
