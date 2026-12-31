#include "MarkdownBlockFormat.h"

#include <algorithm>
#include <utility>

// Making quotes and blocks of code, and plain text of them again.

namespace transom {

using markdown::kNoNode;

std::optional<MarkdownBlockFormat::Edits> MarkdownBlockFormat::quotes() const {
    std::vector<Extent> extents;
    for (const Selection& selection : selections_) {
        const auto extent = extentOf(selection);
        const bool isNew = extent && std::ranges::none_of(extents, [&](const Extent& other) {
                               return startOf(tree_[extent->first]) <= endOf(tree_[other.last]);
                           });
        if (isNew) {
            extents.push_back(*extent);
        }
    }
    if (extents.empty()) {
        return std::nullopt;
    }
    const bool isQuoted =
        std::ranges::all_of(extents, [&](const Extent& extent) { return quoteAround(extent.container) != kNoNode; });
    Edits edits;
    std::size_t end = 0;
    for (const Extent& extent : extents) {
        if (!isQuoted) {
            addQuote(extent, edits);
            continue;
        }
        const NodeId quote = quoteAround(extent.container);
        const bool isInside = extent.container != quote;
        const Extent whole{.container = quote,
                           .first = isInside ? childAround(extent.first, quote) : extent.first,
                           .last = isInside ? childAround(extent.last, quote) : extent.last};
        // Two selections can be in the same list of a quote.
        if (startOf(tree_[whole.first]) >= end) {
            removeQuote(quote, whole, edits);
            end = endOf(tree_[whole.last]) + 1;
        }
    }
    return edits;
}

void MarkdownBlockFormat::addQuote(const Extent& extent, Edits& edits) const {
    const std::size_t end = endOf(tree_[extent.last]);
    for (std::optional<Line> line = lineAt(startOf(tree_[extent.first])); line && line->start <= end;
         line = lineAfter(*line)) {
        const Place place = inside(*line, extent.container);
        const bool isEmpty =
            place.end >= line->end || slice(place.end, line->end).find_first_not_of(kSpaces) == std::string_view::npos;
        edits.push_back({.start = place.start,
                         .end = place.end,
                         .text = place.before + (isEmpty ? ">" : "> ") + place.after,
                         .isClosing = false});
    }
}

void MarkdownBlockFormat::removeQuote(NodeId quote, const Extent& extent, Edits& edits) const {
    const bool isFirst = tree_[extent.first].previous == kNoNode;
    const Line first = lineAt(startOf(tree_[isFirst ? quote : extent.first]));
    const std::size_t end = endOf(tree_[extent.last]);
    if (const std::string gap = isFirst ? gapAbove(first, startOf(tree_[quote])) : ""; !gap.empty()) {
        edits.push_back({.start = first.start, .end = first.start, .text = gap, .isClosing = false});
    }
    for (std::optional<Line> line = first; line && line->start <= end; line = lineAfter(*line)) {
        const Place place = inside(*line, tree_[quote].parent);
        const std::size_t mark = std::min(text_.find_first_not_of(kSpaces, place.start), line->end);
        if (mark < line->end && text_[mark] == '>') {
            const bool hasSpace = mark + 1 < line->end && text_[mark + 1] == ' ';
            edits.push_back({.start = mark, .end = mark + (hasSpace ? 2 : 1), .text = {}, .isClosing = false});
        }
    }
    addGapBefore(lineAfter(lineAt(end)), edits);
}

// MARK: Blocks of code

std::optional<MarkdownBlockFormat::Edits> MarkdownBlockFormat::codeBlocks() const {
    std::vector<NodeId> code;
    bool isAllCode = true;
    for (const Selection& selection : selections_) {
        for (const NodeId leaf : leavesIn(selection)) {
            isAllCode = isAllCode && tree_[leaf].kind == NodeKind::CodeBlock;
            code.push_back(leaf);
        }
    }
    makeUnique(code);
    if (code.empty()) {
        return std::nullopt;
    }
    Edits edits;
    if (isAllCode) {
        for (const NodeId id : code) {
            removeFences(tree_[id], edits);
        }
        return edits;
    }
    std::size_t end = 0;
    for (const Selection& selection : selections_) {
        const auto extent = extentOf(selection);
        if (extent && startOf(tree_[extent->first]) >= end) {
            addFences(*extent, edits);
            end = endOf(tree_[extent->last]) + 1;
        }
    }
    return edits.empty() ? std::nullopt : std::optional(edits);
}

void MarkdownBlockFormat::addFences(const Extent& extent, Edits& edits) const {
    const Line first = lineAt(startOf(tree_[extent.first]));
    const Line last = lineAt(endOf(tree_[extent.last]));
    std::string fence = "```";
    while (slice(first.start, last.end).find(fence) != std::string_view::npos) {
        fence += '`';
    }
    const Place start = inside(first, extent.container);
    const std::string prefix = prefixOf(first, start);
    edits.push_back({.start = start.start,
                     .end = start.end,
                     .text = start.before + fence + lineBreak_ + prefix + start.after,
                     .isClosing = false});
    for (std::optional<Line> line = lineAfter(first); line && line->start <= last.start; line = lineAfter(*line)) {
        const Place place = inside(*line, extent.container);
        if (place.start == place.end && !place.before.empty() && line->text < line->end) {
            edits.push_back({.start = place.start, .end = place.start, .text = place.before, .isClosing = false});
        }
    }
    edits.push_back({.start = last.end, .end = last.end, .text = lineBreak_ + prefix + fence, .isClosing = true});
}

void MarkdownBlockFormat::removeFences(const Node& code, Edits& edits) const {
    const std::size_t start = startOf(code);
    const Line first = lineAt(start);
    const Line last = lineAt(endOf(code));
    if (const std::string gap = gapAbove(first, code.isFenced ? start : first.text); !gap.empty()) {
        edits.push_back({.start = first.start, .end = first.start, .text = gap, .isClosing = false});
    }
    if (!code.isFenced) {
        for (std::optional<Line> line = first; line && line->start <= last.start; line = lineAfter(*line)) {
            const Place outside = inside(*line, code.parent);
            const Place text = inside(*line, code.parent, kTab);
            if (line->text < line->end) {
                edits.push_back(
                    {.start = outside.start, .end = text.end, .text = outside.before + text.after, .isClosing = false});
            }
        }
        addGapBefore(lineAfter(last), edits);
        return;
    }
    const std::string_view end = withoutEndSpaces(slice(inside(last, code.parent).end, last.end));
    const std::size_t marks = end.size() - std::min(end.find_first_not_of(kSpaces), end.size());
    const bool isClosed = last.start != first.start && std::cmp_greater_equal(marks, code.fenceLength) &&
                          end.find_first_not_of(code.fence, end.size() - marks) == std::string_view::npos;
    const std::optional<Line> body = lineAfter(first);
    if (last.start == first.start || !body || (isClosed && body->start == last.start)) {
        edits.push_back({.start = start, .end = last.end, .text = {}, .isClosing = false});
        return;
    }
    const Place text = inside(*body, code.parent);
    edits.push_back({.start = start, .end = text.start, .text = {}, .isClosing = false});
    if (isClosed) {
        edits.push_back(
            {.start = lineBefore(last).value_or(last).end, .end = last.end, .text = {}, .isClosing = false});
    }
    addGapBefore(lineAfter(last), edits);
}

} // namespace transom
