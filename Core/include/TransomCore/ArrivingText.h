#pragma once

#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"

#include <cstdint>
#include <vector>

namespace transom {

// A piece of a text to ask for: from a line's start, or from a place.
struct TextPiece {
    // False when there's nothing to ask for now.
    bool isNeeded = false;
    bool isByLine = false;
    LineIndex line;
    ByteOffset start;
    std::int64_t length = 0;
};

// A text that arrives in pieces. It says which to ask for next, so that what someone is looking at comes
// first, as §9 of the protocol's spec has it.
class ArrivingText {
public:
    // Nothing is known of it yet.
    ArrivingText() = default;
    ArrivingText(std::int64_t size, std::int64_t lines, const Rope& beginning);

    // All of the text, some of which can be missing.
    [[nodiscard]] Rope text() const { return text_; }
    // Up to the first part that's missing.
    [[nodiscard]] Rope beginning() const;
    [[nodiscard]] bool isWhole() const { return isSizeKnown_ && text_.missingBytes() == 0; }

    // Someone is looking at a line. If it hasn't arrived, it's what's asked for next.
    void want(LineIndex line);
    // What to ask for now. It counts as asked for from then on.
    TextPiece next();
    // Puts in the answer to a request. False when it can't be a part of this text.
    bool take(const TextPiece& asked, ByteOffset start, LineIndex line, std::int64_t size, const Rope& piece);

private:
    TextPiece ask(const TextPiece& piece);
    [[nodiscard]] std::vector<ByteRange> notAskedFor() const;
    TextPiece wantedPiece(const std::vector<ByteRange>& needed);

    Rope text_;
    bool isSizeKnown_ = false;
    bool knowsLines_ = false;
    std::vector<TextPiece> asked_;
    // The end of the last piece, where the next one starts.
    ByteOffset after_;
    bool isWanted_ = false;
    LineIndex wanted_;
};

} // namespace transom
