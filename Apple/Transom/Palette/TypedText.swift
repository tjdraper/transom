#if os(macOS)
import Foundation
import TransomCore

/// A name in the parts that were typed and those between them.
struct TypedText: Equatable {
    struct Part: Equatable {
        let text: String
        let isTyped: Bool
    }

    let parts: [Part]

    /// `typed` counts bytes of UTF-8, in order and apart.
    init(_ text: String, typed: [Range<Int>] = []) {
        let bytes = Array(text.utf8)
        var parts: [Part] = []
        func add(_ range: Range<Int>, isTyped: Bool) {
            if !range.isEmpty {
                parts.append(Part(text: String(bytes: bytes[range], encoding: .utf8) ?? "", isTyped: isTyped))
            }
        }
        var end = 0
        for range in typed {
            add(end ..< range.lowerBound, isTyped: false)
            add(range, isTyped: true)
            end = range.upperBound
        }
        add(end ..< bytes.count, isTyped: false)
        self.parts = parts
    }

    init(_ text: String, _ match: transom.NameMatch) {
        self.init(text, typed: (0 ..< match.partCount()).map { index in
            let part = match.part(index)
            return Int(part.start.value) ..< Int(part.end.value)
        })
    }

    var string: String {
        parts.map(\.text).joined()
    }

    /// With what was typed in bold.
    var attributed: AttributedString {
        parts.reduce(into: AttributedString()) { whole, part in
            var text = AttributedString(part.text)
            text.inlinePresentationIntent = part.isTyped ? .stronglyEmphasized : nil
            whole += text
        }
    }
}
#endif
