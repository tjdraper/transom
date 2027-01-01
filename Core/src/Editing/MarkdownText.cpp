#include "MarkdownText.h"

#include "../Markdown/BlockReader.h"
#include "../Markdown/TypingPlace.h"

#include <algorithm>
#include <utility>

namespace transom {

using markdown::kNoNode;

std::size_t MarkdownText::boxLength(std::string_view text) {
    if (text.size() < 3 || text[0] != '[' || text[2] != ']' ||
        std::string_view(" xX").find(text[1]) == std::string_view::npos ||
        (text.size() > 3 && kSpaces.find(text[3]) == std::string_view::npos)) {
        return 0;
    }
    return std::min(text.find_first_not_of(kSpaces, 3), text.size());
}

MarkdownText::MarkdownText(std::string_view text, bool usesTabs, std::string_view lineBreak)
    : text_(text), usesTabs_(usesTabs), lineBreak_(lineBreak),
      tree_(markdown::BlockReader(text, markdown::Extensions::forEditing()).read()) {}

MarkdownText::Line MarkdownText::lineAt(std::size_t offset) const {
    const std::size_t newline = text_.substr(0, offset).rfind('\n');
    const std::size_t start = newline == std::string_view::npos ? 0 : newline + 1;
    const std::size_t end = std::min(text_.find_first_of("\r\n", start), text_.size());
    return {.start = start, .end = end, .text = std::min(text_.find_first_not_of(kBeforeText, start), end)};
}

bool MarkdownText::isEmptyFrom(std::size_t offset, const Line& line) const {
    return offset >= line.end || text_.substr(offset).starts_with(markdown::TypingPlace::kStandIn);
}

std::optional<MarkdownText::Line> MarkdownText::lineBefore(const Line& line) const {
    return line.start == 0 ? std::nullopt : std::optional(lineAt(line.start - 1));
}

std::optional<MarkdownText::Line> MarkdownText::lineAfter(const Line& line) const {
    const std::size_t newline = text_.find('\n', line.end);
    return newline == std::string_view::npos ? std::nullopt : std::optional(lineAt(newline + 1));
}

int MarkdownText::column(std::size_t offset) const {
    int column = 0;
    for (std::size_t place = lineAt(offset).start; place < offset; ++place) {
        column = columnAfter(column, text_[place]);
    }
    return column;
}

std::size_t MarkdownText::markerEnd(const Node& item) const {
    return markdown::markerEnd(text_, item);
}

std::size_t MarkdownText::textStart(const Node& item) const {
    const std::size_t end = lineAt(startOf(item)).end;
    const std::size_t text = std::min(text_.find_first_not_of(kSpaces, markerEnd(item)), end);
    return text + boxLength(slice(text, end));
}

TextChange MarkdownText::shifted(const Line& line, std::size_t text, std::size_t textEnd, int columns,
                                 std::string_view newText) const {
    if (columns >= 0) {
        const bool isWithTabs = usesTabs_ && columns % kTab == 0 && column(text) % kTab == 0;
        const auto count = static_cast<std::size_t>(isWithTabs ? columns / kTab : columns);
        return {.range = bytes(text, textEnd),
                .text = std::string(count, isWithTabs ? '\t' : ' ') + std::string(newText)};
    }
    const int until = std::max(column(text) + columns, 0);
    std::size_t start = text;
    while (start > line.start && kSpaces.find(text_[start - 1]) != std::string_view::npos && column(start) > until) {
        --start;
    }
    // A tab can go further than was asked for.
    const int missing = std::max(until - column(start), 0);
    return {.range = bytes(start, textEnd),
            .text = std::string(static_cast<std::size_t>(start < text ? missing : 0), ' ') + std::string(newText)};
}

std::string MarkdownText::gapAbove(const Line& line, std::size_t mark) const {
    const std::optional<Line> above = lineBefore(line);
    const std::string_view prefix = slice(line.start, mark);
    if (!above || above->text == above->end || prefix.find_first_not_of(kBeforeText) != std::string_view::npos) {
        return {};
    }
    return std::string(withoutEndSpaces(prefix)) + lineBreak_;
}

MarkdownText::Place MarkdownText::inside(const Line& line, NodeId container, int more) const {
    return markdown::placeInside(text_, tree_, {.start = line.start, .end = line.end}, container, more);
}

std::string MarkdownText::prefixOf(const Line& line, const Place& place) const {
    std::string prefix(slice(line.start, place.start));
    for (char& character : prefix) {
        character = kBeforeText.find(character) == std::string_view::npos ? ' ' : character;
    }
    return prefix + place.before;
}

// MARK: What keeps blocks apart

bool MarkdownText::isClosed(const Node& code) const {
    const Line first = lineAt(startOf(code));
    const Line last = lineAt(endOf(code));
    const std::string_view end = withoutEndSpaces(slice(inside(last, code.parent).end, last.end));
    const std::size_t marks = end.size() - std::min(end.find_first_not_of(kSpaces), end.size());
    return code.isFenced && last.start != first.start && std::cmp_greater_equal(marks, code.fenceLength) &&
           end.find_first_not_of(code.fence, end.size() - marks) == std::string_view::npos;
}

bool MarkdownText::isBelowText(NodeId block) const {
    const NodeId above = tree_[block].previous;
    if (above == kNoNode) {
        return false;
    }
    const NodeKind kind = tree_[above].kind;
    return kind == NodeKind::Paragraph || kind == NodeKind::Heading || kind == NodeKind::List ||
           kind == NodeKind::BlockQuote;
}

FormattedMarkdown MarkdownText::withLineAbove(std::size_t block) const {
    const std::string prefix = blankPrefix(block);
    return edited({{.range = bytes(block, block),
                    .text = lineBreak_ + std::string(withoutEndSpaces(prefix)) + lineBreak_ + prefix}},
                  block, block);
}

FormattedMarkdown MarkdownText::withLineBelow(std::size_t end, const std::string& prefix) const {
    std::string added = lineBreak_ + std::string(withoutEndSpaces(prefix)) + lineBreak_ + prefix;
    const std::size_t cursor = end + added.size();
    return edited({{.range = bytes(end, end), .text = std::move(added)}}, cursor, cursor);
}

std::string MarkdownText::blankPrefix(std::size_t offset) const {
    std::string prefix(slice(lineAt(offset).start, offset));
    for (char& character : prefix) {
        character = kBeforeText.find(character) == std::string_view::npos ? ' ' : character;
    }
    return prefix;
}

FormattedMarkdown MarkdownText::edited(Changes changes, std::size_t anchor, std::size_t head) {
    const auto offset = [](std::size_t place) { return ByteOffset{static_cast<std::int64_t>(place)}; };
    return {.changes = std::move(changes),
            .selections = {Selection{.anchor = offset(anchor), .head = offset(head), .goalX = {}}}};
}

} // namespace transom
