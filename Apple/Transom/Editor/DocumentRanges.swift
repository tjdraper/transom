#if os(macOS)
import CxxStdlib
import Foundation
import TransomCore
import TransomKit

// Swift doesn't see the `<` that C++ gets from `<=>`.
nonisolated extension transom.ByteOffset: @retroactive Comparable {
    public static func < (left: Self, right: Self) -> Bool { left.value < right.value }
}

extension transom.ByteRange {
    init(start: TransomKit.ByteOffset, end: TransomKit.ByteOffset) {
        self.init(
            start: transom.ByteOffset(value: Int64(start.bytes)), end: transom.ByteOffset(value: Int64(end.bytes))
        )
    }
}

extension transom.Document {
    func byteRange(_ range: NSRange) -> transom.ByteRange {
        let clamped = clamped(range)
        return transom.ByteRange(
            start: byte(transom.Utf16Offset(value: Int64(clamped.location))),
            end: byte(transom.Utf16Offset(value: Int64(NSMaxRange(clamped)))))
    }

    func nsRange(_ start: transom.ByteOffset, _ end: transom.ByteOffset) -> NSRange {
        let location = Int(utf16(start).value)
        return NSRange(location: location, length: Int(utf16(end).value) - location)
    }

    func clamped(_ range: NSRange) -> NSRange {
        let length = Int(utf16Count())
        let start = min(max(range.location, 0), length)
        return NSRange(location: start, length: min(max(range.length, 0), length - start))
    }

    func string(in range: NSRange) -> String {
        String(
            utf16Text(
                transom.Utf16Range(
                    start: transom.Utf16Offset(value: Int64(range.location)),
                    end: transom.Utf16Offset(value: Int64(NSMaxRange(range))))))
    }
}
#endif
