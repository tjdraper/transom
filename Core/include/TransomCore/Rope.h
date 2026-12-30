#pragma once

#include "TransomCore/Positions.h"

#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <utility>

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

// Some of a text that hasn't arrived.
struct MissingText {
    bool isFound = false;
    ByteRange range;
    // The newlines before it, and in it.
    LineIndex line;
    std::int64_t newlines = 0;
};

// What's here of a line, from its start on.
struct ArrivedLine {
    // False when nothing says where it starts yet, and then the range is empty, and only about where it is.
    bool isStarted = false;
    // Whether more of it is still to come.
    bool isCut = false;
    ByteRange range;
};

// Immutable UTF-8 text in a balanced tree. Copying one is a pointer copy, so undo, background
// parsing, and saving each hold their own version without copying the text.
//
// Some of it can be missing while it arrives, with its size and its newlines known. It reads as spaces, and a
// place inside it is only about where its line is.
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
    // Not named `end`, which Swift takes for an iterator and won't call.
    [[nodiscard]] ByteOffset endOffset() const { return {byteCount()}; }

    // A range that reaches past the text is cut to fit it.
    [[nodiscard]] Rope slice(ByteRange requested) const;
    [[nodiscard]] Rope replacing(ByteRange requested, const Rope& replacement) const;
    [[nodiscard]] std::string string(ByteRange requested) const;
    [[nodiscard]] std::string string() const { return string({{0}, endOffset()}); }
    // Copies part of the text that's in it to a buffer with room for it.
    void copyBytes(ByteRange range, char* buffer) const;

    // The leaf holding `offset`, or an empty chunk at the end of the text.
    [[nodiscard]] Chunk chunk(ByteOffset offset) const;

    [[nodiscard]] Utf16Offset utf16(ByteOffset offset) const;
    [[nodiscard]] ByteOffset byte(Utf16Offset offset) const;
    [[nodiscard]] LineIndex line(ByteOffset offset) const;
    [[nodiscard]] ByteOffset lineStart(LineIndex line) const;
    // The nearest place at or before one that isn't between a character's bytes.
    [[nodiscard]] ByteOffset boundary(ByteOffset offset) const;
    // Before the line's newline.
    [[nodiscard]] ByteOffset lineEnd(LineIndex line) const;
    // The bytes of the longest line, of what's here.
    [[nodiscard]] std::int64_t longestLine() const;

    // Whether two are the very same tree, which says that they're the same text without reading any of it.
    [[nodiscard]] bool isSameTree(const Rope& other) const { return root_ == other.root_; }
    // How many bytes are the same from the start of both, and from their ends. What the two share isn't read.
    [[nodiscard]] static std::int64_t sameStart(const Rope& one, const Rope& other);
    [[nodiscard]] static std::int64_t sameEnd(const Rope& one, const Rope& other);

    // A text that's still to come.
    static Rope missing(std::int64_t bytes, std::int64_t newlines);
    [[nodiscard]] std::int64_t missingBytes() const;
    [[nodiscard]] bool isMissingIn(ByteRange range) const;
    // The first part that hasn't arrived, at or after a place.
    [[nodiscard]] MissingText nextMissing(ByteOffset from) const;
    [[nodiscard]] ArrivedLine arrivedLine(LineIndex line) const;
    // The same text with a piece of what was missing. What's here already stays. `startsLine` is whether the
    // piece is known to start where its line does. Without `knowsNewlines`, what's still missing after it is
    // taken to have none. Nothing when the piece can't be where it says it is.
    [[nodiscard]] std::optional<Rope> filled(ByteOffset start, LineIndex line, bool startsLine, const Rope& piece,
                                             bool knowsNewlines) const;

private:
    using NodePointer = std::shared_ptr<const Node>;
    explicit Rope(NodePointer root) : root_(std::move(root)) {}
    [[nodiscard]] ByteRange clamped(ByteRange range) const;
    NodePointer root_;
};

} // namespace transom
