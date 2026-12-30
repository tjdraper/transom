#pragma once

#include <compare>
#include <cstdint>

namespace transom {

// Swift can call an `==` that's written out, but not one the compiler derives from `<=>`.

struct ByteOffset {
    std::int64_t value = 0;
    friend bool operator==(const ByteOffset& left, const ByteOffset& right) { return left.value == right.value; }
    friend auto operator<=>(const ByteOffset& left, const ByteOffset& right) { return left.value <=> right.value; }
    friend ByteOffset operator+(ByteOffset offset, std::int64_t bytes) { return {offset.value + bytes}; }
    friend ByteOffset operator-(ByteOffset offset, std::int64_t bytes) { return {offset.value - bytes}; }
    friend std::int64_t operator-(ByteOffset left, ByteOffset right) { return left.value - right.value; }
};

struct Utf16Offset {
    std::int64_t value = 0;
    friend bool operator==(const Utf16Offset& left, const Utf16Offset& right) { return left.value == right.value; }
    friend auto operator<=>(const Utf16Offset& left, const Utf16Offset& right) { return left.value <=> right.value; }
};

struct LineIndex {
    std::int64_t value = 0;
    friend bool operator==(const LineIndex& left, const LineIndex& right) { return left.value == right.value; }
    friend auto operator<=>(const LineIndex& left, const LineIndex& right) { return left.value <=> right.value; }
    friend LineIndex operator+(LineIndex line, std::int64_t lines) { return {line.value + lines}; }
    friend LineIndex operator-(LineIndex line, std::int64_t lines) { return {line.value - lines}; }
    friend std::int64_t operator-(LineIndex left, LineIndex right) { return left.value - right.value; }
};

struct ByteRange {
    ByteOffset start;
    ByteOffset end;
    [[nodiscard]] std::int64_t length() const { return end - start; }
    [[nodiscard]] bool isEmpty() const { return end <= start; }
    friend bool operator==(const ByteRange&, const ByteRange&) = default;
};

struct LineRange {
    LineIndex first;
    // Not included.
    LineIndex end;
};

struct Utf16Range {
    Utf16Offset start;
    Utf16Offset end;
};

} // namespace transom
