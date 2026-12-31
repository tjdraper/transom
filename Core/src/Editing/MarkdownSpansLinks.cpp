#include "../Markdown/Letters.h"
#include "../Markdown/Links.h"
#include "MarkdownSpans.h"

#include <algorithm>
#include <utility>

// Making links, and finding the address of one.

namespace transom {

using markdown::kNoNode;
using markdown::NodeKind;

std::optional<MarkdownSpans::Range> MarkdownSpans::addressOf(NodeId link) const {
    const Node& node = reading_.tree[link];
    const Range whole = rangeOf(node);
    const std::size_t bracket = whole.start + (node.kind == NodeKind::Image ? 2 : 1);
    std::size_t offset = node.lastChild == kNoNode ? bracket : rangeOf(reading_.tree[node.lastChild]).end;
    if (!slice({.start = offset, .end = whole.end}).starts_with("](")) {
        return std::nullopt;
    }
    offset = std::min(text_.find_first_not_of(" \t\r\n", offset + 2), whole.end);
    const auto address = markdown::linkAddress(slice({.start = offset, .end = whole.end}));
    const std::size_t length = address ? address->length : 0;
    const std::size_t bracketLength = text_[offset] == '<' ? 1 : 0;
    return Range{.start = offset + bracketLength, .end = offset + length - bracketLength};
}

markdown::NodeId MarkdownSpans::linkMeeting(std::size_t block, Range range) const {
    NodeId found = kNoNode;
    reading_.tree.walk(reading_.blocks[block].id, [&](NodeId id, bool isEntering) {
        const Node& node = reading_.tree[id];
        const Range source = rangeOf(node);
        const bool isMet =
            range.start == range.end ? source.start < range.start && range.start < source.end : source.meets(range);
        const bool isAround = source.start <= range.start && range.end <= source.end;
        if (isEntering && isMet && (node.kind == NodeKind::Link || (node.kind == NodeKind::Image && isAround))) {
            found = id;
        }
    });
    return found;
}

// Something that's only partly in a link's text would end where the link does.
MarkdownSpans::Range MarkdownSpans::withWholeSpans(std::size_t block, Range range) const {
    for (bool isWider = true; isWider;) {
        isWider = false;
        reading_.tree.walk(reading_.blocks[block].id, [&](NodeId id, bool isEntering) {
            const Node& node = reading_.tree[id];
            const Range source = rangeOf(node);
            if (!isEntering || id == reading_.blocks[block].id || !source.meets(range) ||
                (node.kind == NodeKind::Text && node.isVerbatim) || node.kind == NodeKind::SoftBreak) {
                return;
            }
            const bool isAround = source.start <= range.start && range.end <= source.end;
            const bool isWithin = range.start <= source.start && source.end <= range.end;
            const bool canHoldLink = node.firstChild != kNoNode && node.kind != NodeKind::Image;
            const bool isInMarks = isAround && canHoldLink && !isWithin &&
                                   (range.start < spanOf(id).inside.start || spanOf(id).inside.end < range.end);
            if (!isWithin && (!isAround || !canHoldLink || isInMarks)) {
                range = {.start = std::min(range.start, source.start), .end = std::max(range.end, source.end)};
                isWider = true;
            }
        });
    }
    return range;
}

void MarkdownSpans::addLink(const Selection& selection, bool isEscaped, Links& links) const {
    const ByteRange selected = selection.range();
    Range range{.start = static_cast<std::size_t>(selected.start.value),
                .end = static_cast<std::size_t>(selected.end.value)};
    const std::optional<std::size_t> block = blockAt(range.start);
    const bool isBlankLine = range.start == range.end && isEmptyPlace(range.start);
    // A link is in one block, and has no other link in it.
    if ((!block && !isBlankLine) || range.start < links.end ||
        (block && range.end > reading_.blocks[*block].text.end + 1)) {
        links.selections.push_back(selection);
        return;
    }
    const auto select = [&](Range place) {
        links.selections.push_back({.anchor = {static_cast<std::int64_t>(place.start)},
                                    .head = {static_cast<std::int64_t>(place.end)},
                                    .goalX = {}});
        links.isPossible = true;
    };
    const auto add = [&](std::size_t place, std::string text, bool isClosing) {
        links.edits.push_back({.start = place, .end = place, .text = std::move(text), .isClosing = isClosing});
    };
    if (block) {
        range.end = std::min(range.end, reading_.blocks[*block].text.end);
        while (range.start < range.end && markdown::isSpace(text_[range.start])) {
            ++range.start;
        }
        while (range.start < range.end && markdown::isSpace(text_[range.end - 1])) {
            --range.end;
        }
        if (const NodeId link = linkMeeting(*block, range); link != kNoNode) {
            const Range whole = rangeOf(reading_.tree[link]);
            links.end = whole.end;
            if (slice(whole).starts_with('[') || slice(whole).starts_with("![")) {
                const auto address = addressOf(link);
                address ? select(*address) : links.selections.push_back(selection);
                return;
            }
            // An address by itself, which is still to get a text.
            const std::string& address = reading_.tree[link].literal;
            const std::size_t brackets = slice(whole).starts_with('<') ? 2 : 0;
            const std::size_t written = whole.end - whole.start - brackets;
            const std::string scheme = address.substr(0, address.size() - std::min(address.size(), written));
            if (brackets > 0) {
                links.edits.push_back({.start = whole.start, .end = whole.start + 1, .text = {}, .isClosing = false});
                links.edits.push_back({.start = whole.end - 1, .end = whole.end, .text = {}, .isClosing = false});
            }
            add(whole.start, "[", false);
            add(whole.start, "](" + scheme, true);
            add(whole.end, ")", true);
            links.made.push_back(whole.start);
            select({.start = whole.start, .end = whole.start});
            return;
        }
        if (range.start == range.end) {
            range = wordAround(range.start, reading_.blocks[*block].text).value_or(range);
        }
        if (range.start < range.end) {
            range = withWholeSpans(*block, range);
        }
    }
    links.made.push_back(range.start);
    links.end = range.end;
    add(range.start, "[", false);
    for (std::size_t offset = range.start; isEscaped && offset < range.end; ++offset) {
        const bool isBracket = text_[offset] == '[' || text_[offset] == ']';
        if (isBracket && (offset == 0 || text_[offset - 1] != '\\')) {
            add(offset, "\\", false);
        }
    }
    const bool hasText = range.start < range.end;
    if (hasText) {
        add(range.end, "](", false);
    }
    add(range.end, hasText ? ")" : "]()", true);
    select({.start = range.end, .end = range.end});
}

std::optional<FormattedMarkdown> MarkdownSpans::linked() const {
    for (const bool isEscaped : {false, true}) {
        Links links;
        for (const Selection& selection : selections_) {
            addLink(selection, isEscaped, links);
        }
        if (!links.isPossible) {
            return std::nullopt;
        }
        // Every new one has to be read as a link.
        std::vector<Selection> starts;
        for (const std::size_t start : links.made) {
            const ByteOffset inside{static_cast<std::int64_t>(start)};
            starts.push_back({.anchor = inside, .head = inside, .goalX = {}});
        }
        starts = formatted(links.edits, starts).selections;
        FormattedMarkdown result = formatted(std::move(links.edits), links.selections);
        const std::string text = applied(text_, result.changes);
        const MarkdownSpans after(text, starts);
        const bool areMade = std::ranges::all_of(starts, [&](const Selection& start) {
            const auto inside = static_cast<std::size_t>(start.head.value);
            const std::optional<std::size_t> block = after.blockAt(inside);
            const NodeId link = block ? after.linkMeeting(*block, {.start = inside, .end = inside}) : kNoNode;
            return link != kNoNode && rangeOf(after.reading_.tree[link]).start + 1 == inside;
        });
        if (areMade) {
            return result;
        }
    }
    return std::nullopt;
}

} // namespace transom
