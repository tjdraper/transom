#include "MarkdownEdits.h"

#include <algorithm>
#include <utility>

namespace transom {

namespace {

std::size_t moved(const std::vector<MarkdownEdit>& edits, std::size_t offset) {
    std::size_t place = offset;
    for (const MarkdownEdit& edit : edits) {
        if (edit.start > offset) {
            break;
        }
        if (edit.start == edit.end) {
            place += edit.start == offset && edit.isClosing ? 0 : edit.text.size();
        } else if (offset < edit.end) {
            return place - (offset - edit.start) + std::min(offset - edit.start, edit.text.size());
        } else {
            place = place + edit.text.size() - (edit.end - edit.start);
        }
    }
    return place;
}

} // namespace

FormattedMarkdown formatted(std::vector<MarkdownEdit> edits, const std::vector<Selection>& selections) {
    std::ranges::stable_sort(edits, [](const MarkdownEdit& left, const MarkdownEdit& right) {
        return std::pair(left.start, left.end) < std::pair(right.start, right.end);
    });
    FormattedMarkdown result;
    const auto after = [&](ByteOffset offset) {
        return ByteOffset{static_cast<std::int64_t>(moved(edits, static_cast<std::size_t>(offset.value)))};
    };
    for (const Selection& selection : selections) {
        result.selections.push_back({.anchor = after(selection.anchor), .head = after(selection.head), .goalX = {}});
    }
    for (MarkdownEdit& edit : edits) {
        result.changes.push_back(
            {.range = {.start = {static_cast<std::int64_t>(edit.start)}, .end = {static_cast<std::int64_t>(edit.end)}},
             .text = std::move(edit.text)});
    }
    return result;
}

std::string applied(std::string_view text, const std::vector<TextChange>& changes) {
    std::string result;
    std::size_t from = 0;
    for (const TextChange& change : changes) {
        const auto start = static_cast<std::size_t>(change.range.start.value);
        result += text.substr(from, start - from);
        result += change.text;
        from = static_cast<std::size_t>(change.range.end.value);
    }
    result += text.substr(from);
    return result;
}

std::size_t markToEscape(std::string_view text) {
    if (text.empty()) {
        return std::string_view::npos;
    }
    if (std::string_view("#>-+*=|~`:_").find(text.front()) != std::string_view::npos) {
        return 0;
    }
    const std::size_t digits = text.find_first_not_of("0123456789");
    const bool isNumber =
        digits != std::string_view::npos && digits > 0 && (text[digits] == '.' || text[digits] == ')');
    return isNumber ? digits : std::string_view::npos;
}

} // namespace transom
