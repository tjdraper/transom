@testable import TransomKit

extension Change {
    /// Makes changes to a short text, to compare.
    static func apply(_ changes: [Change], to text: String) throws -> String {
        try DocumentText(text).applying(changes).string
    }
}
