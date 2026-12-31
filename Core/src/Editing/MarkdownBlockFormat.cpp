#include "MarkdownBlockFormat.h"

#include "../Markdown/BlockReader.h"
#include "../Markdown/Letters.h"
#include "../Markdown/TypingPlace.h"

#include <algorithm>
#include <iterator>

namespace transom {

using markdown::kNoNode;
using markdown::TaskState;
using markdown::Tree;

namespace {

ByteOffset byteOffset(std::size_t offset) {
    return {static_cast<std::int64_t>(offset)};
}

} // namespace

MarkdownBlockFormat::MarkdownBlockFormat(std::string_view text, const std::vector<Selection>& selections, bool usesTabs,
                                         std::string_view lineBreak)
    : MarkdownText(text, usesTabs, lineBreak), selections_(selections) {}

// An empty line is read as if something was typed there, and as a paragraph of its own. What keeps it apart from the
// lines around it is then part of the change.
std::optional<FormattedMarkdown> MarkdownBlockFormat::formatted(std::string_view text,
                                                                const std::vector<Selection>& selections,
                                                                MarkdownFormat format, bool usesTabs,
                                                                std::string_view lineBreak) {
    const auto place = selections.size() == 1 && selections.front().range().isEmpty()
                           ? markdown::TypingPlace::of(text, selections.front().head)
                           : std::nullopt;
    if (!place) {
        const MarkdownBlockFormat blocks(text, selections, usesTabs, lineBreak);
        auto edits = blocks.edits(format);
        if (!edits) {
            return std::nullopt;
        }
        FormattedMarkdown result = transom::formatted(std::move(*edits), selections);
        return blocks.keepsText(applied(text, result.changes), format) ? std::optional(result) : std::nullopt;
    }
    for (const bool isApartBelow : {false, true}) {
        if (auto result = formattedLine(*place, selections, format, usesTabs, lineBreak, isApartBelow)) {
            return result;
        }
    }
    return std::nullopt;
}

std::optional<FormattedMarkdown> MarkdownBlockFormat::formattedLine(const markdown::TypingPlace& place,
                                                                    const std::vector<Selection>& selections,
                                                                    MarkdownFormat format, bool usesTabs,
                                                                    std::string_view lineBreak, bool isApartBelow) {
    const std::size_t cursor = offsetOf(selections.front().head);
    const MarkdownBlockFormat joined(place.text(), selections, usesTabs, lineBreak);
    const Line line = joined.lineAt(cursor);
    const std::string prefix(withoutEndSpaces(joined.slice(line.start, cursor)));
    std::string above;
    std::string below;
    if (const auto leaves = joined.leavesIn(selections.front());
        !leaves.empty() && prefix.find_first_not_of(kBeforeText) == std::string::npos) {
        const Node& leaf = joined.tree_[leaves.front()];
        const bool isText = leaf.kind == NodeKind::Paragraph || leaf.kind == NodeKind::Heading;
        above = isText && startOf(leaf) < line.start ? prefix + std::string(lineBreak) : "";
        below = isApartBelow || (isText && endOf(leaf) > line.end) ? std::string(lineBreak) + prefix : "";
    }
    std::string apart = place.text();
    apart.insert(line.end, below);
    apart.insert(line.start, above);
    const std::vector<Selection> moved{
        Selection{.anchor = byteOffset(cursor + above.size()), .head = byteOffset(cursor + above.size()), .goalX = {}}};
    const MarkdownBlockFormat blocks(apart, moved, usesTabs, lineBreak);
    auto edits = blocks.edits(format);
    if (!edits) {
        return std::nullopt;
    }
    if (!blocks.keepsText(applied(apart, transom::formatted(*edits, moved).changes), format)) {
        return std::nullopt;
    }
    const std::size_t addedAbove = above.size();
    const bool isList = format >= MarkdownFormat::NumberedList && format <= MarkdownFormat::TaskList;
    const auto leaves = blocks.leavesIn(moved.front());
    const NodeId before = leaves.empty() ? kNoNode : blocks.tree_[leaves.front()].previous;
    if (isList && before != kNoNode && blocks.tree_[before].kind == NodeKind::List && blocks.tree_[before].isTight) {
        // It goes on with the list right above.
        above.clear();
    }
    const std::size_t lineEnd = line.end - markdown::TypingPlace::kStandIn.size();
    const auto original = [&](std::size_t offset) {
        if (offset <= line.start + addedAbove) {
            return std::min(offset, line.start);
        }
        std::size_t inJoined = offset - addedAbove;
        if (inJoined > line.end) {
            inJoined = std::max(line.end, inJoined - std::min(inJoined, below.size()));
        }
        return offsetOf(place.original(byteOffset(inJoined)));
    };
    Edits result;
    const bool isChanged = !edits->empty();
    if (isChanged && !above.empty()) {
        result.push_back({.start = line.start, .end = line.start, .text = above, .isClosing = false});
    }
    for (MarkdownEdit& edit : *edits) {
        result.push_back({.start = original(edit.start),
                          .end = original(edit.end),
                          .text = std::move(edit.text),
                          .isClosing = edit.isClosing});
    }
    if (isChanged && !below.empty()) {
        result.push_back({.start = lineEnd, .end = lineEnd, .text = below, .isClosing = true});
    }
    return transom::formatted(std::move(result), selections);
}

std::optional<MarkdownBlockFormat::Edits> MarkdownBlockFormat::edits(MarkdownFormat format) const {
    switch (format) {
    case MarkdownFormat::Paragraph:
        return headings(0);
    case MarkdownFormat::Heading1:
    case MarkdownFormat::Heading2:
    case MarkdownFormat::Heading3:
    case MarkdownFormat::Heading4:
    case MarkdownFormat::Heading5:
    case MarkdownFormat::Heading6:
        return headings(static_cast<int>(format) - static_cast<int>(MarkdownFormat::Paragraph));
    case MarkdownFormat::NumberedList:
    case MarkdownFormat::BulletedList:
    case MarkdownFormat::TaskList:
        return lists(format);
    case MarkdownFormat::CheckTask:
        return checkedTasks();
    case MarkdownFormat::Quote:
        return quotes();
    case MarkdownFormat::CodeBlock:
        return codeBlocks();
    default:
        return std::nullopt;
    }
}

// MARK: Checking

// What code says is something else once it isn't code, and the other way.
bool MarkdownBlockFormat::changesCode(MarkdownFormat format) const {
    return format == MarkdownFormat::CodeBlock ||
           (format == MarkdownFormat::Paragraph && std::ranges::any_of(selections_, [&](const Selection& selection) {
                return std::ranges::any_of(leavesIn(selection),
                                           [&](NodeId id) { return tree_[id].kind == NodeKind::CodeBlock; });
            }));
}

std::string MarkdownBlockFormat::signature(const Tree& tree, bool isWithHeadings) {
    std::string found;
    const auto addText = [&](std::string_view text) {
        std::ranges::copy_if(text, std::back_inserter(found),
                             [](char character) { return !markdown::isSpace(character) && character != '\\'; });
    };
    const auto read = [&](NodeId from) {
        tree.walk(from, [&](NodeId id, bool isEntering) {
            const Node& node = tree[id];
            if (!isEntering) {
                return;
            }
            const std::string_view text = node.content.text();
            if (node.kind == NodeKind::Paragraph) {
                addText(text.substr(boxLength(text)));
            } else if (node.kind == NodeKind::TableCell) {
                addText(text);
            } else if (node.kind == NodeKind::Heading) {
                found += isWithHeadings ? "\n#" + std::to_string(node.level) : "";
                addText(text);
            } else if (isLeaf(node) && node.kind != NodeKind::Item) {
                found += "\n" + std::to_string(static_cast<int>(node.kind)) + node.literal;
                addText(text);
                found += '\n';
            }
        });
    };
    read(Tree::kRoot);
    for (const auto& [label, footnote] : tree.footnotes) {
        found += "\n^" + label;
        read(footnote);
    }
    return found;
}

bool MarkdownBlockFormat::keepsText(const std::string& after, MarkdownFormat format) const {
    const bool isAboutHeadings = (format >= MarkdownFormat::Paragraph && format <= MarkdownFormat::Heading6) ||
                                 format == MarkdownFormat::TaskList;
    return changesCode(format) ||
           signature(tree_, !isAboutHeadings) == signature(markdown::BlockReader(after, {}).read(), !isAboutHeadings);
}

// MARK: Finding blocks

bool MarkdownBlockFormat::isLeaf(const Node& node) {
    switch (node.kind) {
    case NodeKind::Paragraph:
    case NodeKind::Heading:
    case NodeKind::CodeBlock:
    case NodeKind::HtmlBlock:
    case NodeKind::Rule:
    case NodeKind::Table:
    case NodeKind::FrontMatter:
        return true;
    default:
        return node.kind == NodeKind::Item && node.firstChild == kNoNode;
    }
}

std::vector<MarkdownText::NodeId> MarkdownBlockFormat::leaves() const {
    std::vector<NodeId> found;
    const auto find = [&](NodeId from) {
        tree_.walk(from, [&](NodeId id, bool isEntering) {
            if (isEntering && isLeaf(tree_[id])) {
                found.push_back(id);
            }
        });
    };
    find(Tree::kRoot);
    for (const auto& [label, footnote] : tree_.footnotes) {
        find(footnote);
    }
    std::ranges::stable_sort(found, {}, [&](NodeId id) { return startOf(tree_[id]); });
    return found;
}

// From the start of its first line to the end of its last, without one that it only goes up to.
std::pair<std::size_t, std::size_t> MarkdownBlockFormat::linesOf(const Selection& selection) const {
    const ByteRange range = selection.range();
    const std::size_t start = offsetOf(range.start);
    std::size_t end = offsetOf(range.end);
    if (end > start && lineAt(end).start == end) {
        --end;
    }
    const Line last = lineAt(end);
    return {lineAt(start).start, std::max(last.end, last.start)};
}

std::vector<MarkdownText::NodeId> MarkdownBlockFormat::leavesIn(const Selection& selection) const {
    const auto [start, end] = linesOf(selection);
    std::vector<NodeId> found = leaves();
    std::erase_if(found, [&, start = start, end = end](NodeId id) {
        return startOf(tree_[id]) > end || endOf(tree_[id]) < start;
    });
    return found;
}

MarkdownText::NodeId MarkdownBlockFormat::itemAround(NodeId id) const {
    while (id != kNoNode && tree_[id].kind != NodeKind::Item) {
        const NodeKind kind = tree_[id].kind;
        id = kind == NodeKind::BlockQuote || kind == NodeKind::Footnote ? kNoNode : tree_[id].parent;
    }
    return id;
}

MarkdownText::NodeId MarkdownBlockFormat::quoteAround(NodeId id) const {
    while (id != kNoNode && tree_[id].kind != NodeKind::BlockQuote) {
        id = tree_[id].parent;
    }
    return id;
}

int MarkdownBlockFormat::quotesAround(NodeId id) const {
    int count = 0;
    for (NodeId above = tree_[id].parent; above != kNoNode; above = tree_[above].parent) {
        count += tree_[above].kind == NodeKind::BlockQuote ? 1 : 0;
    }
    return count;
}

// The quotes and items that something is in, itself included, from the outermost.
std::vector<MarkdownText::NodeId> MarkdownBlockFormat::containersOf(NodeId id) const {
    std::vector<NodeId> found;
    for (; id != kNoNode; id = tree_[id].parent) {
        const NodeKind kind = tree_[id].kind;
        if (kind == NodeKind::BlockQuote || kind == NodeKind::Item || kind == NodeKind::Footnote) {
            found.push_back(id);
        }
    }
    std::ranges::reverse(found);
    return found;
}

MarkdownText::NodeId MarkdownBlockFormat::childAround(NodeId id, NodeId container) const {
    while (id != kNoNode && tree_[id].parent != container) {
        id = tree_[id].parent;
    }
    return id;
}

std::optional<MarkdownBlockFormat::Extent> MarkdownBlockFormat::extentOf(const Selection& selection) const {
    const std::vector<NodeId> found = leavesIn(selection);
    if (found.empty() ||
        std::ranges::any_of(found, [&](NodeId id) { return tree_[id].kind == NodeKind::FrontMatter; })) {
        return std::nullopt;
    }
    for (NodeId container = tree_[found.front()].parent; container != kNoNode; container = tree_[container].parent) {
        if (const NodeId last = childAround(found.back(), container); last != kNoNode) {
            return Extent{.container = container, .first = childAround(found.front(), container), .last = last};
        }
    }
    return std::nullopt;
}

// Two selections can be in the same block.
void MarkdownBlockFormat::makeUnique(std::vector<NodeId>& ids) {
    std::ranges::sort(ids);
    const auto same = std::ranges::unique(ids);
    ids.erase(same.begin(), same.end());
}

std::size_t MarkdownBlockFormat::contentStart(const Node& leaf) const {
    const std::size_t start = startOf(leaf);
    return std::min(text_.find_first_not_of(kSpaces, start), text_.size());
}

std::size_t MarkdownBlockFormat::afterQuotes(const Line& line, int quotes) const {
    std::size_t place = line.start;
    const auto skipSpaces = [&] { place = std::min(text_.find_first_not_of(kSpaces, place), line.end); };
    skipSpaces();
    for (; quotes > 0 && place < line.end && text_[place] == '>'; --quotes) {
        ++place;
        skipSpaces();
    }
    return place;
}

MarkdownBlockFormat::Place MarkdownBlockFormat::inside(const Line& line, NodeId container, int more) const {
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
            } else if (place < line.end && kSpaces.find(text_[place]) != std::string_view::npos) {
                const int width = columnAfter(column, text_[place]) - column;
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
            column = columnAfter(column, text_[place]);
        }
        tabLeft = 0;
    };
    for (const NodeId id : containersOf(container)) {
        const Node& node = tree_[id];
        if (node.kind == NodeKind::BlockQuote) {
            const std::size_t mark = std::min(text_.find_first_not_of(kSpaces, place), line.end);
            if (missing.empty() && mark < line.end && text_[mark] == '>') {
                goTo(mark + 1);
                take(1);
            } else {
                missing += "> ";
            }
            continue;
        }
        const bool isItem = node.kind == NodeKind::Item;
        int needed = isItem ? node.marker.markerOffset + node.marker.padding : kTab;
        if (lineAt(startOf(node)).start == line.start) {
            const std::size_t end = isItem ? markerEnd(node) : text_.find("]:", startOf(node)) + 2;
            goTo(std::min(end, line.end));
            needed = isItem ? node.marker.padding - static_cast<int>(end - startOf(node)) : 0;
            take(needed);
            if (!isItem) {
                goTo(std::min(text_.find_first_not_of(kSpaces, place), line.end));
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

std::string MarkdownBlockFormat::prefixOf(const Line& line, const Place& place) const {
    std::string prefix(slice(line.start, place.start));
    for (char& character : prefix) {
        character = kBeforeText.find(character) == std::string_view::npos ? ' ' : character;
    }
    return prefix + place.before;
}

bool MarkdownBlockFormat::joinsParagraph(const Line& line) const {
    if (line.text == line.end) {
        return false;
    }
    std::optional<bool> joins;
    tree_.walk(Tree::kRoot, [&](NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        const bool isThere = startOf(node) >= line.start && startOf(node) <= line.end;
        if (!isEntering || joins || !isThere || id == Tree::kRoot || node.kind == NodeKind::List) {
            return;
        }
        switch (node.kind) {
        case NodeKind::BlockQuote:
            joins = false;
            break;
        case NodeKind::Heading:
            joins = isUnderlined(node);
            break;
        case NodeKind::CodeBlock:
            joins = !node.isFenced;
            break;
        case NodeKind::Item:
            joins = node.firstChild == kNoNode || (node.marker.isOrdered && node.marker.start != 1);
            break;
        default:
            joins = true;
        }
    });
    return joins.value_or(false);
}

void MarkdownBlockFormat::addGapBefore(const std::optional<Line>& line, Edits& edits) const {
    if (!line || !joinsParagraph(*line)) {
        return;
    }
    const std::string gap = gapAbove(*line, line->text);
    if (!gap.empty()) {
        edits.push_back({.start = line->start, .end = line->start, .text = gap, .isClosing = true});
    }
}

// MARK: Headings

bool MarkdownBlockFormat::isUnderlined(const Node& heading) const {
    const std::string_view text = text_.substr(contentStart(heading));
    const std::size_t marks = std::min(text.find_first_not_of('#'), text.size());
    return marks == 0 || marks > 6 || (marks < text.size() && !markdown::isSpace(text[marks]));
}

std::optional<MarkdownBlockFormat::Edits> MarkdownBlockFormat::headings(int level) const {
    std::vector<NodeId> found;
    for (const Selection& selection : selections_) {
        for (const NodeId id : leavesIn(selection)) {
            const Node& leaf = tree_[id];
            // A task's text can't be a heading.
            const NodeId item = leaf.parent;
            const bool isTask = item != kNoNode && tree_[item].task != TaskState::None && leaf.previous == kNoNode;
            const bool isText = leaf.kind == NodeKind::Heading || (leaf.kind == NodeKind::Paragraph && !isTask);
            if (isText || level == 0) {
                found.push_back(id);
            }
        }
    }
    makeUnique(found);
    const auto isKind = [&](NodeKind kind) { return [this, kind](NodeId id) { return tree_[id].kind == kind; }; };
    if (found.empty()) {
        return std::nullopt;
    }
    if (level == 0 && std::ranges::none_of(found, isKind(NodeKind::Heading))) {
        // One thing at a time, as Backspace does.
        if (std::ranges::all_of(found, isKind(NodeKind::CodeBlock))) {
            return codeBlocks();
        }
        const std::vector<ListTarget> targets = listTargets();
        if (std::ranges::any_of(targets, &ListTarget::isItem)) {
            return unlisted(targets);
        }
        if (std::ranges::all_of(found, [&](NodeId id) { return quoteAround(id) != kNoNode; })) {
            return quotes();
        }
        return std::ranges::any_of(found, isKind(NodeKind::Paragraph)) ? std::optional(Edits{}) : std::nullopt;
    }
    Edits edits;
    for (const NodeId id : found) {
        if (level > 0) {
            makeHeading(id, level, edits);
        } else if (tree_[id].kind == NodeKind::Heading) {
            makePlain(tree_[id], edits);
        }
    }
    return edits;
}

// Whether a `\` breaks the line, and isn't one that's written as `\\`.
bool MarkdownBlockFormat::endsWithBreak(const Line& line) const {
    const std::string_view text = slice(line.start, line.end);
    return (text.size() - (text.find_last_not_of('\\') + 1)) % 2 == 1;
}

// A heading is one line, unless it's underlined.
void MarkdownBlockFormat::joinLines(const Node& leaf, Edits& edits) const {
    const std::size_t end = endOf(leaf);
    Line line = lineAt(startOf(leaf));
    for (std::optional<Line> next = lineAfter(line); next && next->start <= end; next = lineAfter(line)) {
        std::size_t last = line.start + withoutEndSpaces(slice(line.start, line.end)).size();
        // It breaks the line only as the very last thing in it.
        last -= last == line.end && endsWithBreak(line) ? 1 : 0;
        edits.push_back({.start = last, .end = next->text, .text = " ", .isClosing = false});
        line = *next;
    }
}

void MarkdownBlockFormat::makeHeading(NodeId id, int level, Edits& edits) const {
    const Node& leaf = tree_[id];
    if (leaf.kind == NodeKind::Heading && leaf.level == level) {
        return;
    }
    const std::size_t start = contentStart(leaf);
    const std::string marks(static_cast<std::size_t>(level), '#');
    if (leaf.kind == NodeKind::Heading && !isUnderlined(leaf)) {
        edits.push_back(
            {.start = start, .end = start + static_cast<std::size_t>(leaf.level), .text = marks, .isClosing = false});
        return;
    }
    std::size_t end = endOf(leaf);
    if (leaf.kind == NodeKind::Heading) {
        const Line underline = lineAt(end);
        const std::size_t from = afterQuotes(underline, quotesAround(id));
        if (level <= 2) {
            const std::size_t length = withoutEndSpaces(slice(from, underline.end)).size();
            edits.push_back({.start = from,
                             .end = from + length,
                             .text = std::string(length, level == 1 ? '=' : '-'),
                             .isClosing = false});
            return;
        }
        end = lineBefore(underline).value_or(underline).end;
        edits.push_back({.start = end, .end = underline.end, .text = {}, .isClosing = false});
    }
    edits.push_back({.start = start, .end = start, .text = marks + " ", .isClosing = false});
    Node text;
    text.source = bytes(startOf(leaf), end);
    joinLines(text, edits);
    // Marks at the end of a heading are no part of it.
    const std::size_t last = lineAt(end).start + withoutEndSpaces(slice(lineAt(end).start, end)).size();
    std::size_t closing = last;
    while (closing > start && text_[closing - 1] == '#') {
        --closing;
    }
    if (closing < last && (closing == start || markdown::isSpace(text_[closing - 1]))) {
        edits.push_back({.start = last - 1, .end = last - 1, .text = "\\", .isClosing = false});
    }
}

void MarkdownBlockFormat::removeHeadingMarks(const Node& heading, Edits& edits) const {
    const std::size_t start = contentStart(heading);
    const Line last = lineAt(endOf(heading));
    if (isUnderlined(heading)) {
        const std::size_t end = lineBefore(last).value_or(last).end;
        edits.push_back({.start = end, .end = last.end, .text = {}, .isClosing = false});
    } else {
        const ByteRange source =
            heading.content.isEmpty() ? bytes(last.end, last.end) : heading.content.source(0, heading.content.size());
        const std::size_t text = offsetOf(source.start);
        edits.push_back({.start = start, .end = text, .text = {}, .isClosing = false});
        const std::size_t escaped = markToEscape(heading.content.text());
        if (escaped != std::string_view::npos) {
            // Only when it would be something else without it.
            const Tree alone = markdown::BlockReader(heading.content.text(), {}).read();
            const NodeId block = alone[Tree::kRoot].firstChild;
            if (block == kNoNode || alone[block].kind != NodeKind::Paragraph) {
                edits.push_back({.start = text + escaped, .end = text + escaped, .text = "\\", .isClosing = false});
            }
        }
        if (slice(offsetOf(source.end), last.end).find('#') != std::string_view::npos) {
            edits.push_back({.start = offsetOf(source.end), .end = last.end, .text = {}, .isClosing = false});
        }
    }
}

void MarkdownBlockFormat::makePlain(const Node& heading, Edits& edits) const {
    removeHeadingMarks(heading, edits);
    const std::size_t start = contentStart(heading);
    const Line first = lineAt(start);
    if (heading.previous != kNoNode && tree_[heading.previous].kind == NodeKind::Paragraph) {
        if (const std::string gap = gapAbove(first, start); !gap.empty()) {
            edits.push_back({.start = first.start, .end = first.start, .text = gap, .isClosing = false});
        }
    }
    addGapBefore(lineAfter(lineAt(endOf(heading))), edits);
}

} // namespace transom
