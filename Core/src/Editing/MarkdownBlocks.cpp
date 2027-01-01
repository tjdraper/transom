#include "MarkdownBlocks.h"

#include "../Markdown/TypingPlace.h"

#include <algorithm>
#include <utility>

namespace transom {

using markdown::kNoNode;

// MARK: Moving items

std::vector<MarkdownBlocks::NodeId> MarkdownBlocks::itemsIn(ByteRange selection) const {
    const auto start = static_cast<std::size_t>(selection.start.value);
    const auto end = static_cast<std::size_t>(selection.end.value);
    const std::size_t first = lineAt(start).start;
    std::vector<NodeId> started;
    NodeId around = kNoNode;
    std::size_t coveredUntil = 0;
    visitAll([&](NodeId id) {
        const Node& node = tree_[id];
        if (node.kind != NodeKind::Item) {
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

// MARK: Taking marks off

MarkdownBlocks::Changes MarkdownBlocks::withoutMark(ByteOffset place) const {
    const auto until = static_cast<std::size_t>(place.value);
    const Line line = lineAt(until);
    NodeId found = kNoNode;
    visitAll([&](NodeId id) {
        const Node& node = tree_[id];
        const bool isMarked = node.kind == NodeKind::Item || node.kind == NodeKind::BlockQuote;
        if (isMarked && startOf(node) >= line.start && startOf(node) < until) {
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

// Whether a line is the last of a footnote, and below its first.
bool MarkdownBlocks::endsFootnote(const Line& line) const {
    bool isLast = false;
    visitAll([&](NodeId id) {
        const Node& node = tree_[id];
        isLast = isLast || (node.kind == NodeKind::Footnote && startOf(node) < line.start &&
                            lineAt(endOf(node)).start == line.start);
    });
    return isLast;
}

MarkdownBlocks::Changes MarkdownBlocks::nextLine(ByteRange selection) const {
    const auto start = static_cast<std::size_t>(selection.start.value);
    const auto end = static_cast<std::size_t>(selection.end.value);
    const Line line = lineAt(start);
    const std::string_view prefix = slice(line.start, line.text);
    if (isEmptyFrom(line.text, line)) {
        const std::size_t mark = prefix.rfind('>');
        if (selection.isEmpty() && endsFootnote(line) && prefix.ends_with(std::string(kTab, ' '))) {
            // Out of the footnote, and below it.
            return {{.range = bytes(line.text - kTab, line.text), .text = {}}};
        }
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
    visitAll([&](NodeId each) {
        const Node& node = tree_[each];
        if (node.kind == NodeKind::Item && startOf(node) >= line.start && markerEnd(node) <= start) {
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
    const Node& around = tree_[tree_[item->parent].parent];
    if (around.kind == NodeKind::Footnote && startOf(around) >= line.start) {
        next += std::string(static_cast<std::size_t>(column(startOf(around)) + kTab), ' ');
    } else {
        next += before.find_first_not_of(kBeforeText) == std::string_view::npos
                    ? std::string(before)
                    : std::string(static_cast<std::size_t>(column(startOf(*item))), ' ');
    }
    next += item->marker.isOrdered ? std::to_string(item->marker.start + 1) + item->marker.character
                                   : std::string(1, item->marker.character);
    next += text_.substr(markEnd, content - markEnd);
    if (boxLength(slice(content, line.end)) > 0) {
        next += "[ ] ";
    }
    return {{.range = bytes(std::max(start, text), std::max({start, text, end})), .text = next}};
}

} // namespace transom
