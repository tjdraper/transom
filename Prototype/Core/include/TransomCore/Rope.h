#pragma once

#include "TransomCore/Positions.h"

#include <memory>
#include <string>
#include <string_view>

namespace transom {

struct TextMetrics {
    std::int64_t bytes = 0;
    std::int64_t utf16Units = 0;
    std::int64_t newlines = 0;

    static TextMetrics measure(std::string_view text);
    friend TextMetrics operator+(const TextMetrics& left, const TextMetrics& right) {
        return {left.bytes + right.bytes, left.utf16Units + right.utf16Units, left.newlines + right.newlines};
    }
};

// Immutable UTF-8 text in a balanced tree. Copying one is a pointer copy, so undo, background
// parsing, and saving each hold their own version without copying the text.
class Rope {
public:
    struct Node;
    struct Chunk {
        std::string_view text;
        ByteOffset start;
    };

    Rope() = default;
    static Rope fromText(std::string text);

    [[nodiscard]] TextMetrics metrics() const;
    [[nodiscard]] std::int64_t byteCount() const { return metrics().bytes; }
    [[nodiscard]] std::int64_t lineCount() const { return metrics().newlines + 1; }
    [[nodiscard]] ByteOffset end() const { return {byteCount()}; }

    [[nodiscard]] Rope slice(ByteRange range) const;
    [[nodiscard]] Rope replacing(ByteRange range, const Rope& replacement) const;
    [[nodiscard]] std::string string(ByteRange range) const;
    [[nodiscard]] std::string string() const { return string({{0}, end()}); }

    // The leaf holding `offset`, or an empty chunk at the end of the text.
    [[nodiscard]] Chunk chunk(ByteOffset offset) const;

    [[nodiscard]] Utf16Offset utf16(ByteOffset offset) const;
    [[nodiscard]] ByteOffset byte(Utf16Offset offset) const;
    [[nodiscard]] LineIndex line(ByteOffset offset) const;
    [[nodiscard]] ByteOffset lineStart(LineIndex line) const;
    // Before the line's newline.
    [[nodiscard]] ByteOffset lineEnd(LineIndex line) const;

private:
    using NodePointer = std::shared_ptr<const Node>;
    explicit Rope(NodePointer root) : root_(std::move(root)) {}
    NodePointer root_;
};

} // namespace transom
