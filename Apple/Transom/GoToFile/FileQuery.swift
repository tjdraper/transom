#if os(macOS)
import Foundation

/// What's typed to find a file, such as `Cart.php:42`, or a whole path.
struct FileQuery: Equatable {
    let name: String
    /// The line after the name, and the column after that.
    let place: EditorPosition.Place?

    init(_ typed: String, inProjectAt folder: String) {
        var parts = typed.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        var numbers: [Int64] = []
        // The last can be empty, while the number is still to be typed.
        while parts.count > 1, numbers.count < 2, let last = parts.last, last.allSatisfy(\.isASCIIDigit) {
            parts.removeLast()
            if let number = Int64(last) {
                numbers.insert(number, at: 0)
            }
        }
        name = parts.joined(separator: ":").relative(to: folder)
        place = numbers.first.map {
            EditorPosition.Place(line: max($0 - 1, 0), column: max((numbers.count > 1 ? numbers[1] : 1) - 1, 0))
        }
    }
}

private extension Character {
    var isASCIIDigit: Bool {
        isASCII && isNumber
    }
}
#endif
