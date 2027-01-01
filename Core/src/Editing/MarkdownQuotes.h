#pragma once

#include "MarkdownText.h"
#include "TransomCore/Positions.h"

#include <cstddef>
#include <string_view>

namespace transom {

// Which straight quotes of a Markdown file are only text, and so can be curly ones, and which way they curl. Those in
// code, tags, and addresses mean something, and so does one that's written as `\"`.
class MarkdownQuotes : public MarkdownText {
public:
    explicit MarkdownQuotes(std::string_view text) : MarkdownText(text, false, "\n") {}

    // What to write instead of the one at a place, or nothing when it has to stay.
    [[nodiscard]] std::string_view curled(ByteOffset place);

private:
    // Not read as part of the line yet, such as a link whose address is still being typed.
    [[nodiscard]] static bool isInUnfinished(std::string_view before);
    [[nodiscard]] bool isInText(std::size_t place);
    [[nodiscard]] static bool isOpening(std::string_view before);
};

} // namespace transom
