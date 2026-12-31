#pragma once

#include "TransomCore/Positions.h"

#include <cstddef>
#include <string>
#include <string_view>
#include <vector>

namespace transom::markdown {

// Text put together from pieces of the file, such as a paragraph's lines without the `>` in front of each. It
// knows where in the file every byte is from.
class MappedText {
public:
    // A piece as it is in the file.
    void append(std::string_view piece, std::int64_t source);
    // One that stands in for what's written there.
    void appendInstead(std::string_view piece, ByteRange source);

    [[nodiscard]] const std::string& text() const { return text_; }
    [[nodiscard]] bool isEmpty() const { return text_.empty(); }
    [[nodiscard]] std::size_t size() const { return text_.size(); }
    void cut(std::size_t size);

    // Where some bytes are from, whatever is between them in the file.
    [[nodiscard]] ByteRange source(std::size_t start, std::size_t end) const;
    [[nodiscard]] MappedText slice(std::size_t start, std::size_t end) const;

    struct Piece {
        std::string_view text;
        ByteRange source;
        bool isVerbatim = true;
    };
    void append(const Piece& piece);
    // The pieces that some bytes are made of.
    [[nodiscard]] std::vector<Piece> pieces(std::size_t start, std::size_t end) const;

private:
    struct Run {
        std::size_t start = 0;
        ByteRange source;
        bool isVerbatim = true;
    };
    [[nodiscard]] std::size_t runAt(std::size_t offset) const;

    std::string text_;
    std::vector<Run> runs_;
};

} // namespace transom::markdown
