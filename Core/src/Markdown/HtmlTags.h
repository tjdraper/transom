#pragma once

#include <cstddef>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom::markdown {

struct HtmlTag {
    // In lowercase.
    std::string name;
    bool isClosing = false;
    std::vector<std::pair<std::string, std::string>> attributes;
    [[nodiscard]] const std::string* attribute(std::string_view name) const;
};

// Finds tags, comments, and the rest of what CommonMark says is HTML. It remembers what a text has no more of, so
// that looking for each one's end never adds up to reading the text over and over.
class HtmlScanner {
public:
    explicit HtmlScanner(std::string_view text) : text_(text) {}

    // The length of what starts at an offset, or 0 when it's only a `<`.
    [[nodiscard]] std::size_t lengthAt(std::size_t offset);

private:
    [[nodiscard]] std::size_t through(std::string_view end, std::size_t from, std::size_t offset, std::size_t& none);

    std::string_view text_;
    std::size_t noComment_ = std::string_view::npos;
    std::size_t noInstruction_ = std::string_view::npos;
    std::size_t noDeclaration_ = std::string_view::npos;
    std::size_t noData_ = std::string_view::npos;
};

// The length of an opening or a closing tag at the start of a text, or 0.
std::size_t openingTagLength(std::string_view text);
std::size_t closingTagLength(std::string_view text);
// What a tag says, or nothing for a comment and the like. The text has to be one of `HtmlScanner`'s.
std::optional<HtmlTag> readTag(std::string_view text);

// Which of CommonMark's seven kinds of HTML block a line starts, or 0. The last can't interrupt a paragraph.
int htmlBlockKind(std::string_view line, bool isInParagraph);
// Whether a line is the last of a block of one of the first five kinds.
bool endsHtmlBlock(std::string_view line, int kind);

} // namespace transom::markdown
