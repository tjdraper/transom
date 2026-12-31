#include "TransomCore/DocumentView.h"

#include <algorithm>
#include <cstddef>
#include <string>
#include <string_view>

// What a key does in a Markdown file's preview, where that isn't what it does in the code.

namespace transom {

namespace {

constexpr std::string_view kSpaces = " \t";

bool isMarkedItem(std::string_view text) {
    if (text.starts_with("- ") || text.starts_with("* ") || text.starts_with("+ ")) {
        return true;
    }
    const std::size_t digits = std::min(text.find_first_not_of("0123456789"), text.size());
    const std::string_view after = text.substr(digits);
    return digits > 0 && digits < 10 && (after.starts_with(". ") || after.starts_with(") "));
}

} // namespace

// What a line starts with before its own text, such as `  > `.
std::string DocumentView::markdownPrefix(ByteOffset place) const {
    const ByteOffset start = rope().lineStart(rope().line(place));
    const std::string before = rope().string({.start = start, .end = place});
    return before.substr(0, std::min(before.find_first_not_of(" \t>"), before.size()));
}

void DocumentView::insertParagraph() {
    document_->endComposing(*this);
    const ByteRange range = primarySelection().anchor <= primarySelection().head
                                ? ByteRange{.start = primarySelection().anchor, .end = primarySelection().head}
                                : ByteRange{.start = primarySelection().head, .end = primarySelection().anchor};
    const LineIndex line = rope().line(range.start);
    const std::string ending(Document::lineBreak(document_->lineEnding()));
    const std::string prefix = markdownPrefix(range.start);
    const std::string before = rope().string({.start = rope().lineStart(line), .end = range.start});
    const std::string_view text = std::string_view(before).substr(prefix.size());
    if (isMarkedItem(text)) {
        const std::string_view content = text.substr(text.find(' ') + 1);
        if (content.find_first_not_of(kSpaces) != std::string_view::npos) {
            insertNewline();
            return;
        }
        // An empty item ends the list.
        replace({.start = rope().lineStart(line), .end = range.end}, prefix + ending + prefix);
        const ByteOffset end = range.start - static_cast<std::int64_t>(before.size()) +
                               static_cast<std::int64_t>(2 * prefix.size() + ending.size());
        setSelection(end, end);
        return;
    }
    // Without a space at the end of the line in between.
    const std::string between = prefix.substr(0, prefix.find_last_not_of(kSpaces) + 1);
    insertText(text.empty() ? ending + prefix : ending + between + ending + prefix);
}

void DocumentView::insertLineBreak() {
    const SelectionSpan selection = primarySelection();
    const ByteOffset place = std::min(selection.anchor, selection.head);
    const std::string prefix = markdownPrefix(place);
    const ByteOffset start = rope().lineStart(rope().line(place)) + static_cast<std::int64_t>(prefix.size());
    // A heading is one line, and there's nothing to break in an empty one.
    if (start == place || rope().string({.start = start, .end = start + 1}) == "#") {
        insertParagraph();
        return;
    }
    insertText("\\" + std::string(Document::lineBreak(document_->lineEnding())) + prefix);
}

} // namespace transom
