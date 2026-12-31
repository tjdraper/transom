#pragma once

#include "TransomCore/Document.h"

#include <cstddef>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

struct MarkdownEdit {
    std::size_t start = 0;
    std::size_t end = 0;
    std::string text;
    // Goes after a cursor that's right where it's added, such as the marks that end what's selected.
    bool isClosing = false;
};

// What one of the Format menu's commands does to a file.
struct FormattedMarkdown {
    // In order, and each counts in the text as it was.
    std::vector<TextChange> changes;
    // In the text as it is after them.
    std::vector<Selection> selections;
};

// Puts edits in order, and has the selections stay with their text.
FormattedMarkdown formatted(std::vector<MarkdownEdit> edits, const std::vector<Selection>& selections);
std::string applied(std::string_view text, const std::vector<TextChange>& changes);

// Where a `\` keeps text at the start of a paragraph from being something else, such as `- `. None is `npos`.
std::size_t markToEscape(std::string_view text);

} // namespace transom
