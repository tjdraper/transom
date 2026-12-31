#include "../Markdown/Letters.h"
#include "MarkdownBlockFormat.h"

#include <algorithm>
#include <iterator>
#include <ranges>
#include <utility>

// Making lists and tasks, and plain text of them again.

namespace transom {

using markdown::kNoNode;
using markdown::TaskState;
using markdown::Tree;

namespace {

constexpr std::string_view kBox = "[ ] ";

} // namespace

std::vector<MarkdownBlockFormat::ListTarget> MarkdownBlockFormat::listTargets() const {
    std::vector<ListTarget> found;
    for (const Selection& selection : selections_) {
        for (const NodeId leaf : leavesIn(selection)) {
            const NodeId item = itemAround(leaf);
            const NodeKind kind = tree_[leaf].kind;
            if (item == kNoNode && kind != NodeKind::Paragraph && kind != NodeKind::Heading) {
                continue;
            }
            found.push_back({.id = item == kNoNode ? leaf : item, .isItem = item != kNoNode});
        }
    }
    // One that's in another comes after it.
    std::ranges::sort(found, {},
                      [&](const ListTarget& target) { return std::pair(startOf(tree_[target.id]), target.id); });
    const auto same = std::ranges::unique(found, {}, &ListTarget::id);
    found.erase(same.begin(), same.end());
    return found;
}

bool MarkdownBlockFormat::isListed(const Node& item, MarkdownFormat format) {
    if (format == MarkdownFormat::TaskList || item.task != TaskState::None) {
        return format == MarkdownFormat::TaskList && item.task != TaskState::None;
    }
    return item.marker.isOrdered == (format == MarkdownFormat::NumberedList);
}

std::optional<MarkdownBlockFormat::Edits> MarkdownBlockFormat::lists(MarkdownFormat format) const {
    const std::vector<ListTarget> targets = listTargets();
    if (targets.empty()) {
        return std::nullopt;
    }
    if (std::ranges::all_of(
            targets, [&](const ListTarget& target) { return target.isItem && isListed(tree_[target.id], format); })) {
        return unlisted(targets);
    }
    ListEdits list{.format = format, .edits = {}, .shifts = {}, .markers = {}, .bullet = 0};
    tree_.walk(Tree::kRoot, [&](NodeId id, bool isEntering) {
        if (isEntering && list.bullet == 0 && isBulleted(id)) {
            list.bullet = tree_[id].marker.character;
        }
    });
    list.bullet = list.bullet == 0 ? '-' : list.bullet;
    bool isDone = false;
    for (const ListTarget& target : targets) {
        if (!target.isItem) {
            if (format != MarkdownFormat::TaskList || canBeTask(tree_[target.id])) {
                enlist(target.id, list);
                isDone = true;
            }
        } else if (isListed(tree_[target.id], format)) {
            list.markers[target.id] = {.number = tree_[target.id].marker.start,
                                       .character = tree_[target.id].marker.character};
        } else {
            isDone = relist(target.id, list) || isDone;
        }
    }
    addShifts(list.shifts, list.edits);
    return isDone ? std::optional(std::move(list.edits)) : std::nullopt;
}

bool MarkdownBlockFormat::isBulleted(NodeId id) const {
    return id != kNoNode && tree_[id].kind == NodeKind::List && !tree_[id].marker.isOrdered;
}

MarkdownBlockFormat::Marker MarkdownBlockFormat::nextMarker(NodeId id, bool isItem, const ListEdits& list) const {
    const Node& node = tree_[id];
    NodeId before = node.previous;
    NodeId after = node.next;
    if (isItem) {
        before = before == kNoNode ? tree_[node.parent].previous : before;
        after = after == kNoNode ? tree_[node.parent].next : after;
    }
    // The last item of a list right above.
    const NodeId last = before != kNoNode && tree_[before].kind == NodeKind::List ? tree_[before].lastChild : before;
    const auto given = last == kNoNode ? list.markers.end() : list.markers.find(last);
    if (list.format != MarkdownFormat::NumberedList) {
        if (given != list.markers.end() && given->second.number == 0) {
            return given->second;
        }
        for (const NodeId beside : {before, after}) {
            if (isBulleted(beside)) {
                return {.number = 0, .character = tree_[beside].marker.character};
            }
        }
        return {.number = 0, .character = list.bullet};
    }
    if (given != list.markers.end() && given->second.number > 0) {
        return {.number = given->second.number + 1, .character = given->second.character};
    }
    if (last != kNoNode && tree_[last].kind == NodeKind::Item && tree_[last].marker.isOrdered) {
        return {.number = tree_[last].marker.start + 1, .character = tree_[last].marker.character};
    }
    return {.number = 1, .character = '.'};
}

// A task's text is a paragraph. A heading of one line can become one.
bool MarkdownBlockFormat::canBeTask(const Node& leaf) const {
    return leaf.kind == NodeKind::Paragraph ||
           (leaf.kind == NodeKind::Heading &&
            markdown::trimmed(leaf.content.text()).find('\n') == std::string_view::npos);
}

bool MarkdownBlockFormat::relist(NodeId id, ListEdits& list) const {
    const Node& item = tree_[id];
    const Line line = lineAt(startOf(item));
    const std::size_t start = startOf(item);
    const std::size_t end = markerEnd(item);
    const std::size_t text = std::min(text_.find_first_not_of(kSpaces, end), line.end);
    const bool isTask = list.format == MarkdownFormat::TaskList;
    if (isTask) {
        const NodeId first = item.firstChild;
        if (first != kNoNode && (!canBeTask(tree_[first]) || text == line.end)) {
            return false;
        }
        list.edits.push_back(
            {.start = text, .end = text, .text = (text == end ? " " : "") + std::string(kBox), .isClosing = false});
        if (first != kNoNode && tree_[first].kind == NodeKind::Heading) {
            removeHeadingMarks(tree_[first], list.edits);
        }
        list.markers[id] = {.number = item.marker.start, .character = item.marker.character};
        return true;
    }
    if (item.task != TaskState::None) {
        list.edits.push_back({.start = text, .end = textStart(item), .text = {}, .isClosing = false});
    }
    if (item.marker.isOrdered == (list.format == MarkdownFormat::NumberedList)) {
        list.markers[id] = {.number = item.marker.start, .character = item.marker.character};
        return true;
    }
    const Marker marker = nextMarker(id, true, list);
    const std::string written = (marker.number > 0 ? std::to_string(marker.number) : "") + marker.character;
    list.markers[id] = marker;
    list.edits.push_back({.start = start, .end = end, .text = written, .isClosing = false});
    shift(id, line, static_cast<int>(written.size()) - static_cast<int>(end - start), list.shifts);
    return true;
}

// Makes a paragraph or a heading an item, or each of its lines when several are selected.
void MarkdownBlockFormat::enlist(NodeId id, ListEdits& list) const {
    const Node& leaf = tree_[id];
    std::vector<Line> lines;
    std::vector<Line> selected;
    for (std::optional<Line> line = lineAt(startOf(leaf)); line && line->start <= endOf(leaf);
         line = lineAfter(*line)) {
        lines.push_back(*line);
        const bool isSelected = std::ranges::any_of(selections_, [&](const Selection& selection) {
            const auto [start, end] = linesOf(selection);
            return line->start <= end && line->end >= start;
        });
        if (isSelected) {
            selected.push_back(*line);
        }
    }
    const bool isEach = leaf.kind == NodeKind::Paragraph && selected.size() > 1;
    const auto add = [&](std::size_t place) {
        Marker marker = nextMarker(id, false, list);
        if (const auto given = list.markers.find(id); given != list.markers.end()) {
            marker = given->second;
            marker.number += marker.number > 0 ? 1 : 0;
        }
        list.markers[id] = marker;
        std::string written = (marker.number > 0 ? std::to_string(marker.number) : "") + marker.character + " ";
        const auto width = static_cast<int>(written.size());
        const bool hasBox = boxLength(slice(place, lineAt(place).end)) > 0;
        if (list.format == MarkdownFormat::TaskList && !hasBox) {
            written += kBox;
        }
        list.edits.push_back({.start = place, .end = place, .text = written, .isClosing = false});
        return width;
    };
    if (!isEach) {
        const int width = add(contentStart(leaf));
        if (list.format == MarkdownFormat::TaskList && leaf.kind == NodeKind::Heading) {
            removeHeadingMarks(leaf, list.edits);
        } else {
            shift(id, lines.front(), width, list.shifts);
        }
        return;
    }
    const int quotes = quotesAround(id);
    for (std::size_t index = 0; index < lines.size(); ++index) {
        const Line& line = lines[index];
        const auto isSelected = [&](const Line& other) {
            return other.start >= selected.front().start && other.start <= selected.back().start;
        };
        if (isSelected(line)) {
            add(index == 0 ? contentStart(leaf) : afterQuotes(line, quotes));
        } else if (index > 0 && isSelected(lines[index - 1])) {
            const std::string gap = std::string(withoutEndSpaces(slice(line.start, line.text))) + lineBreak_;
            list.edits.push_back({.start = line.start, .end = line.start, .text = gap, .isClosing = true});
        }
        // What broke the line would only show now.
        if (endsWithBreak(line) && index + 1 < lines.size() && (isSelected(line) || isSelected(lines[index + 1]))) {
            list.edits.push_back({.start = line.end - 1, .end = line.end, .text = {}, .isClosing = false});
        }
    }
}

// Has all the lines but the first go along with a marker that's now another length.
void MarkdownBlockFormat::shift(NodeId id, const Line& first, int columns, Shifts& shifts) const {
    const int quotes = quotesAround(id);
    for (std::optional<Line> line = lineAfter(first); columns != 0 && line && line->start <= endOf(tree_[id]);
         line = lineAfter(*line)) {
        shifts[{line->start, quotes}] += columns;
    }
}

void MarkdownBlockFormat::addShifts(const Shifts& shifts, Edits& edits) const {
    Edits moves;
    for (const auto& [place, columns] : shifts) {
        const Line line = lineAt(place.first);
        const std::size_t text = afterQuotes(line, place.second);
        if (text < line.end && columns != 0) {
            TextChange change = shifted(line, text, text, columns, "");
            moves.push_back({.start = offsetOf(change.range.start),
                             .end = offsetOf(change.range.end),
                             .text = std::move(change.text),
                             .isClosing = false});
        }
    }
    // In front of what else is added at the same place.
    edits.insert(edits.begin(), std::make_move_iterator(moves.begin()), std::make_move_iterator(moves.end()));
}

MarkdownBlockFormat::Edits MarkdownBlockFormat::unlisted(const std::vector<ListTarget>& targets) const {
    Edits edits;
    Shifts shifts;
    std::vector<std::size_t> starts;
    for (const ListTarget& target : targets) {
        if (target.isItem) {
            starts.push_back(lineAt(startOf(tree_[target.id])).start);
        }
    }
    for (const ListTarget& target : targets) {
        if (!target.isItem) {
            continue;
        }
        const Node& item = tree_[target.id];
        const Line line = lineAt(startOf(item));
        if (const std::string gap = gapAbove(line, startOf(item)); !gap.empty()) {
            edits.push_back({.start = line.start, .end = line.start, .text = gap, .isClosing = false});
        }
        edits.push_back({.start = startOf(item), .end = textStart(item), .text = {}, .isClosing = false});
        shift(target.id, line, -item.marker.padding, shifts);
        const std::optional<Line> below = lineAfter(lineAt(endOf(item)));
        if (below && !std::ranges::binary_search(starts, below->start)) {
            addGapBefore(below, edits);
        }
    }
    addShifts(shifts, edits);
    return edits;
}

std::optional<MarkdownBlockFormat::Edits> MarkdownBlockFormat::checkedTasks() const {
    std::vector<NodeId> tasks;
    for (const Selection& selection : selections_) {
        for (const NodeId leaf : leavesIn(selection)) {
            NodeId item = leaf;
            while (item != kNoNode && tree_[item].task == TaskState::None) {
                item = tree_[item].parent;
            }
            if (item != kNoNode) {
                tasks.push_back(item);
            }
        }
    }
    makeUnique(tasks);
    if (tasks.empty()) {
        return std::nullopt;
    }
    const bool isAnyOpen = std::ranges::any_of(tasks, [&](NodeId id) { return tree_[id].task == TaskState::Open; });
    Edits edits;
    for (const NodeId id : tasks) {
        if ((tree_[id].task == TaskState::Open) == isAnyOpen) {
            const std::size_t place = offsetOf(tree_[id].taskSource.start) + 1;
            edits.push_back({.start = place, .end = place + 1, .text = isAnyOpen ? "x" : " ", .isClosing = false});
        }
    }
    return edits;
}

} // namespace transom
