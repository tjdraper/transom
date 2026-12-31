#include "MarkdownBlocks.h"

#include "../Markdown/BlockReader.h"
#include "../Markdown/TypingPlace.h"

#include <algorithm>
#include <utility>

namespace transom {

namespace {

using markdown::kNoNode;
using markdown::NodeKind;

constexpr std::string_view kSpaces = " \t";
constexpr std::string_view kBeforeText = " \t>";
constexpr int kTab = 4;

std::string_view withoutEndSpaces(std::string_view text) {
    return text.substr(0, text.find_last_not_of(kSpaces) + 1);
}

int columnAfter(int column, char character) {
    return character == '\t' ? column + kTab - (column % kTab) : column + 1;
}

// How long a task's box is at the start of some text, with the spaces after it.
std::size_t boxLength(std::string_view text) {
    if (text.size() < 3 || text[0] != '[' || text[2] != ']' ||
        std::string_view(" xX").find(text[1]) == std::string_view::npos ||
        (text.size() > 3 && kSpaces.find(text[3]) == std::string_view::npos)) {
        return 0;
    }
    return std::min(text.find_first_not_of(kSpaces, 3), text.size());
}

ByteRange bytes(std::size_t start, std::size_t end) {
    return {.start = {static_cast<std::int64_t>(start)}, .end = {static_cast<std::int64_t>(end)}};
}

} // namespace

MarkdownBlocks::MarkdownBlocks(std::string_view text, bool usesTabs, std::string_view lineBreak)
    : text_(text), usesTabs_(usesTabs), lineBreak_(lineBreak), tree_(markdown::BlockReader(text, {}).read()) {}

// MARK: Lines

MarkdownBlocks::Line MarkdownBlocks::lineAt(std::size_t offset) const {
    const std::size_t newline = text_.substr(0, offset).rfind('\n');
    const std::size_t start = newline == std::string_view::npos ? 0 : newline + 1;
    const std::size_t end = std::min(text_.find_first_of("\r\n", start), text_.size());
    return {.start = start, .end = end, .text = std::min(text_.find_first_not_of(kBeforeText, start), end)};
}

bool MarkdownBlocks::isEmptyFrom(std::size_t offset, const Line& line) const {
    return offset >= line.end || text_.substr(offset).starts_with(markdown::TypingPlace::kStandIn);
}

std::optional<MarkdownBlocks::Line> MarkdownBlocks::lineBefore(const Line& line) const {
    return line.start == 0 ? std::nullopt : std::optional(lineAt(line.start - 1));
}

int MarkdownBlocks::column(std::size_t offset) const {
    int column = 0;
    for (std::size_t place = lineAt(offset).start; place < offset; ++place) {
        column = columnAfter(column, text_[place]);
    }
    return column;
}

std::size_t MarkdownBlocks::markerEnd(const Node& item) const {
    const std::size_t start = startOf(item);
    return item.marker.isOrdered ? text_.find(item.marker.character, start) + 1 : start + 1;
}

std::size_t MarkdownBlocks::textStart(const Node& item) const {
    const std::size_t end = lineAt(startOf(item)).end;
    const std::size_t text = std::min(text_.find_first_not_of(kSpaces, markerEnd(item)), end);
    return text + boxLength(slice(text, end));
}

// MARK: Moving items

std::vector<MarkdownBlocks::NodeId> MarkdownBlocks::itemsIn(ByteRange selection) const {
    const auto start = static_cast<std::size_t>(selection.start.value);
    const auto end = static_cast<std::size_t>(selection.end.value);
    const std::size_t first = lineAt(start).start;
    std::vector<NodeId> started;
    NodeId around = kNoNode;
    std::size_t coveredUntil = 0;
    tree_.walk(markdown::Tree::kRoot, [&](NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        if (!isEntering || node.kind != NodeKind::Item) {
            return;
        }
        if (startOf(node) <= start && start <= endOf(node)) {
            around = id;
        }
        const bool isStarted = startOf(node) >= first && startOf(node) < end;
        if (isStarted && (started.empty() || startOf(node) >= coveredUntil)) {
            started.push_back(id);
            coveredUntil = endOf(node);
        }
    });
    if (!selection.isEmpty() && !started.empty()) {
        return started;
    }
    return around == kNoNode ? std::vector<NodeId>{} : std::vector<NodeId>{around};
}

MarkdownBlocks::NodeId MarkdownBlocks::itemAbove(NodeId item) const {
    const NodeId above = tree_[tree_[item].parent].parent;
    const bool isItem = above != kNoNode && tree_[above].kind == NodeKind::Item &&
                        lineAt(startOf(tree_[above])).start != lineAt(startOf(tree_[item])).start;
    return isItem ? above : kNoNode;
}

MarkdownBlocks::Changes MarkdownBlocks::indented(ByteRange selection) const {
    const std::vector<NodeId> items = itemsIn(selection);
    const NodeId before = items.empty() ? kNoNode : tree_[items.front()].previous;
    if (before == kNoNode) {
        return {};
    }
    const Node& item = tree_[before];
    const NodeId list = item.lastChild;
    const int from = column(startOf(tree_[items.front()]));
    if (list != kNoNode && tree_[list].kind == NodeKind::List) {
        const Node& last = tree_[tree_[list].lastChild];
        return moved(items, column(startOf(last)) - from, &last);
    }
    int until = column(startOf(item)) + item.marker.padding;
    if (usesTabs_) {
        until += (kTab - (until % kTab)) % kTab;
    }
    return moved(items, until - from, nullptr);
}

MarkdownBlocks::Changes MarkdownBlocks::outdented(ByteRange selection) const {
    const std::vector<NodeId> items = itemsIn(selection);
    const NodeId above = items.empty() ? kNoNode : itemAbove(items.front());
    if (above == kNoNode) {
        return {};
    }
    return moved(items, column(startOf(tree_[above])) - column(startOf(tree_[items.front()])), &tree_[above]);
}

MarkdownBlocks::Changes MarkdownBlocks::moved(const std::vector<NodeId>& items, int columns, const Node* before) const {
    Changes changes;
    int number = before != nullptr && before->marker.isOrdered ? before->marker.start : 0;
    for (const NodeId id : items) {
        const Node& item = tree_[id];
        const std::size_t start = startOf(item);
        const std::size_t end = markerEnd(item);
        std::string marker(slice(start, end));
        if (item.marker.isOrdered && (before == nullptr || before->marker.isOrdered)) {
            marker = std::to_string(++number) + (before == nullptr ? item.marker.character : before->marker.character);
        } else if (!item.marker.isOrdered && before != nullptr && !before->marker.isOrdered) {
            marker = before->marker.character;
        }
        Line line = lineAt(start);
        changes.push_back(shifted(line, start, end, columns, marker));
        // What's inside has to be as far in as the item's own text is.
        const int inside = columns + std::max(static_cast<int>(marker.size()) - static_cast<int>(end - start), 0);
        while (true) {
            const std::size_t next = text_.find('\n', line.end);
            if (next == std::string_view::npos || next + 1 > endOf(item)) {
                break;
            }
            line = lineAt(next + 1);
            if (line.text < line.end && inside != 0) {
                changes.push_back(shifted(line, line.text, line.text, inside, ""));
            }
        }
    }
    return changes;
}

TextChange MarkdownBlocks::shifted(const Line& line, std::size_t text, std::size_t textEnd, int columns,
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

// MARK: Taking marks off

std::string MarkdownBlocks::gapAbove(const Line& line, std::size_t mark) const {
    const std::optional<Line> above = lineBefore(line);
    const std::string_view prefix = slice(line.start, mark);
    if (!above || above->text == above->end || prefix.find_first_not_of(kBeforeText) != std::string_view::npos) {
        return {};
    }
    return std::string(withoutEndSpaces(prefix)) + lineBreak_;
}

MarkdownBlocks::Changes MarkdownBlocks::withoutMark(ByteOffset place) const {
    const auto until = static_cast<std::size_t>(place.value);
    const Line line = lineAt(until);
    NodeId found = kNoNode;
    tree_.walk(markdown::Tree::kRoot, [&](NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        const bool isMarked = node.kind == NodeKind::Item || node.kind == NodeKind::BlockQuote;
        if (isEntering && isMarked && startOf(node) >= line.start && startOf(node) < until) {
            found = id;
        }
    });
    if (found == kNoNode) {
        return {};
    }
    const Node& node = tree_[found];
    if (node.kind == NodeKind::BlockQuote) {
        return withoutQuote(found, until);
    }
    if (until > textStart(node) || until < markerEnd(node)) {
        return {};
    }
    const std::size_t box = std::min(text_.find_first_not_of(kSpaces, markerEnd(node)), line.end);
    if (boxLength(slice(box, line.end)) > 0) {
        return {{.range = bytes(box, textStart(node)), .text = {}}};
    }
    const Changes changes = itemAbove(found) == kNoNode ? Changes{} : outdented({.start = place, .end = place});
    return changes.empty() ? withoutMarker(node, until) : changes;
}

MarkdownBlocks::Changes MarkdownBlocks::withoutMarker(const Node& item, std::size_t place) const {
    Line line = lineAt(startOf(item));
    const std::string gap = gapAbove(line, startOf(item));
    Changes changes;
    if (!gap.empty()) {
        changes.push_back({.range = bytes(line.start, line.start), .text = gap});
    }
    changes.push_back({.range = bytes(startOf(item), place), .text = {}});
    const std::size_t end = endOf(item);
    while (true) {
        const std::size_t next = text_.find('\n', line.end);
        if (next == std::string_view::npos || next + 1 > end) {
            break;
        }
        line = lineAt(next + 1);
        if (line.text < line.end) {
            changes.push_back(shifted(line, line.text, line.text, -item.marker.padding, ""));
        }
    }
    // A number other than 1 right below a paragraph is only more of its text.
    const NodeId after = item.next;
    if (after != kNoNode && tree_[after].marker.isOrdered && tree_[after].marker.start != 1) {
        const Line below = lineAt(startOf(tree_[after]));
        const std::optional<Line> above = lineBefore(below);
        const bool isRightBelow = above && above->start == line.start;
        const std::string apart = isRightBelow ? gapAbove(below, startOf(tree_[after])) : "";
        if (!apart.empty()) {
            changes.push_back({.range = bytes(below.start, below.start), .text = apart});
        }
    }
    return changes;
}

MarkdownBlocks::Changes MarkdownBlocks::withoutQuote(NodeId quote, std::size_t place) const {
    const std::size_t start = startOf(tree_[quote]);
    if (slice(start, place).find_first_not_of(kBeforeText) != std::string_view::npos) {
        return {};
    }
    Line line = lineAt(start);
    const auto marksBefore = std::ranges::count(slice(line.start, start), '>');
    const std::string gap = gapAbove(line, start);
    Changes changes;
    if (!gap.empty()) {
        changes.push_back({.range = bytes(line.start, line.start), .text = gap});
    }
    // Only its first paragraph leaves the quote, with each of its lines.
    const NodeId first = tree_[quote].firstChild;
    const std::size_t end = first == kNoNode ? line.end : endOf(tree_[first]);
    while (true) {
        std::size_t mark = line.start;
        for (auto count = marksBefore; mark < line.text; ++mark) {
            if (text_[mark] == '>' && count-- == 0) {
                break;
            }
        }
        if (mark < line.text) {
            const bool hasSpace = mark + 1 < line.end && text_[mark + 1] == ' ';
            changes.push_back({.range = bytes(mark, mark + (hasSpace ? 2 : 1)), .text = {}});
        }
        const std::size_t next = text_.find('\n', line.end);
        if (next == std::string_view::npos || next + 1 > end) {
            return changes;
        }
        line = lineAt(next + 1);
    }
}

// MARK: Return

MarkdownBlocks::Changes MarkdownBlocks::nextLine(ByteRange selection) const {
    const auto start = static_cast<std::size_t>(selection.start.value);
    const auto end = static_cast<std::size_t>(selection.end.value);
    const Line line = lineAt(start);
    const std::string_view prefix = slice(line.start, line.text);
    if (isEmptyFrom(line.text, line)) {
        const std::size_t mark = prefix.rfind('>');
        if (mark == std::string_view::npos || !selection.isEmpty()) {
            return {};
        }
        // An empty line of a quote ends it, along with the one that kept it apart from the text above.
        const std::string_view outside = prefix.substr(0, mark);
        const std::optional<Line> above = lineBefore(line);
        const bool isApart = above && above->text == above->end;
        return {{.range = bytes(isApart ? above->start : line.start, line.end),
                 .text = std::string(withoutEndSpaces(outside)) + lineBreak_ + std::string(outside)}};
    }
    const Node* item = nullptr;
    NodeId id = kNoNode;
    tree_.walk(markdown::Tree::kRoot, [&](NodeId each, bool isEntering) {
        const Node& node = tree_[each];
        if (isEntering && node.kind == NodeKind::Item && startOf(node) >= line.start && markerEnd(node) <= start) {
            item = &node;
            id = each;
        }
    });
    if (item == nullptr || startOf(*item) > line.end) {
        return {};
    }
    const std::size_t text = textStart(*item);
    if (selection.isEmpty() && isEmptyFrom(text, line)) {
        // An empty item ends the list, or goes back to the one around it.
        const Changes changes = outdented(selection);
        return changes.empty() ? withoutMarker(*item, line.end) : changes;
    }
    const std::size_t markEnd = markerEnd(*item);
    const std::size_t content = std::min(text_.find_first_not_of(kSpaces, markEnd), line.end);
    std::string next = lineBreak_;
    if (!tree_[item->parent].isTight) {
        next += std::string(withoutEndSpaces(prefix)) + lineBreak_;
    }
    // In front of the marker there can be another item's, such as in `- - one`.
    const std::string_view before = slice(line.start, startOf(*item));
    next += before.find_first_not_of(kBeforeText) == std::string_view::npos
                ? std::string(before)
                : std::string(static_cast<std::size_t>(column(startOf(*item))), ' ');
    next += item->marker.isOrdered ? std::to_string(item->marker.start + 1) + item->marker.character
                                   : std::string(1, item->marker.character);
    next += text_.substr(markEnd, content - markEnd);
    if (boxLength(slice(content, line.end)) > 0) {
        next += "[ ] ";
    }
    return {{.range = bytes(std::max(start, text), std::max({start, text, end})), .text = next}};
}

} // namespace transom
