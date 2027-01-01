#include "ContainerPlace.h"

#include <algorithm>

namespace transom::markdown {

namespace {

constexpr std::string_view kSpaces = " \t";
constexpr int kTab = 4;
constexpr int kFootnoteColumns = 4;

int columnAfter(int column, char character) {
    return character == '\t' ? column + kTab - (column % kTab) : column + 1;
}

std::size_t startOf(const Node& node) {
    return static_cast<std::size_t>(node.source.start.value);
}

} // namespace

LineBounds lineBoundsAt(std::string_view text, std::size_t offset) {
    const std::size_t newline = text.substr(0, offset).rfind('\n');
    const std::size_t start = newline == std::string_view::npos ? 0 : newline + 1;
    return {.start = start, .end = std::min(text.find_first_of("\r\n", start), text.size())};
}

std::size_t markerEnd(std::string_view text, const Node& item) {
    const std::size_t start = startOf(item);
    return item.marker.isOrdered ? text.find(item.marker.character, start) + 1 : start + 1;
}

std::vector<NodeId> containersOf(const Tree& tree, NodeId id) {
    std::vector<NodeId> found;
    for (; id != kNoNode; id = tree[id].parent) {
        const NodeKind kind = tree[id].kind;
        if (kind == NodeKind::BlockQuote || kind == NodeKind::Item || kind == NodeKind::Footnote) {
            found.push_back(id);
        }
    }
    std::ranges::reverse(found);
    return found;
}

ContainerPlace placeInside(std::string_view text, const Tree& tree, LineBounds line, NodeId container, int more) {
    std::size_t place = line.start;
    int column = 0;
    // Of the tab before `place`, for what's only partly in there.
    int tabUsed = 0;
    int tabLeft = 0;
    std::string missing;
    const auto take = [&](int columns) {
        while (columns > 0) {
            if (tabLeft > 0) {
                const int taken = std::min(columns, tabLeft);
                tabUsed += taken;
                tabLeft -= taken;
                columns -= taken;
            } else if (place < line.end && kSpaces.find(text[place]) != std::string_view::npos) {
                const int width = columnAfter(column, text[place]) - column;
                column += width;
                tabUsed = 0;
                tabLeft = width;
                ++place;
            } else {
                return columns;
            }
        }
        return 0;
    };
    const auto goTo = [&](std::size_t next) {
        for (; place < next; ++place) {
            column = columnAfter(column, text[place]);
        }
        tabLeft = 0;
    };
    for (const NodeId id : containersOf(tree, container)) {
        const Node& node = tree[id];
        if (node.kind == NodeKind::BlockQuote) {
            const std::size_t mark = std::min(text.find_first_not_of(kSpaces, place), line.end);
            if (missing.empty() && mark < line.end && text[mark] == '>') {
                goTo(mark + 1);
                take(1);
            } else {
                missing += "> ";
            }
            continue;
        }
        const bool isItem = node.kind == NodeKind::Item;
        int needed = isItem ? node.marker.markerOffset + node.marker.padding : kFootnoteColumns;
        if (startOf(node) >= line.start && startOf(node) <= line.end) {
            const std::size_t end = isItem ? markerEnd(text, node) : text.find("]:", startOf(node)) + 2;
            goTo(std::min(end, line.end));
            needed = isItem ? node.marker.padding - static_cast<int>(end - startOf(node)) : 0;
            take(needed);
            if (!isItem) {
                goTo(std::min(text.find_first_not_of(kSpaces, place), line.end));
            }
            continue;
        }
        const int left = missing.empty() ? take(needed) : needed;
        missing += std::string(static_cast<std::size_t>(left), ' ');
    }
    if (missing.empty()) {
        take(more);
    }
    if (tabLeft > 0) {
        return {.start = place - 1,
                .end = place,
                .before = std::string(static_cast<std::size_t>(tabUsed), ' '),
                .after = std::string(static_cast<std::size_t>(tabLeft), ' ')};
    }
    return {.start = place, .end = place, .before = missing, .after = {}};
}

} // namespace transom::markdown
