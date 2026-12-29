#include "TransomCore/DocumentView.h"

#include "Editing/Indenter.h"
#include "Editing/Surroundings.h"

#include <algorithm>
#include <limits>
#include <optional>
#include <string>
#include <string_view>
#include <utility>

namespace transom {

namespace {

// How one line is commented out. Without anything to end it, it ends with the line.
struct Marks {
    std::string open;
    std::string close;

    [[nodiscard]] bool isEmpty() const { return open.empty(); }
    // PHPStorm leaves no room inside marks that come from HTML.
    [[nodiscard]] std::string_view space() const { return close.empty() || open == "/*" ? " " : ""; }
};

Marks marksFor(Document& document, Surroundings& around, const SurroundingLine& line) {
    const ByteOffset start = line.start + static_cast<std::int64_t>(line.isBlank() ? 0 : line.indent());
    const LanguageInfo* info = around.language(start);
    // The HTML in a template is commented out as the template, so what it holds isn't run either.
    const LanguageInfo* own = document.language().info();
    if (info != nullptr && own != nullptr && own->id == "twig" && info->id == "html") {
        info = own;
    }
    if (info == nullptr) {
        return {};
    }
    if (!line.isBlank() && document.isBetweenJsxTags(start)) {
        return {.open = "{/*", .close = "*/}"};
    }
    if (!info->lineComment.empty()) {
        return {.open = std::string(info->lineComment), .close = {}};
    }
    return {.open = std::string(info->blockComment.open), .close = std::string(info->blockComment.close)};
}

} // namespace

void DocumentView::toggleLineComment() {
    document_->endComposing(*this);
    Surroundings around(*document_);
    struct CommentedLine {
        LineIndex index;
        Marks marks;
        bool isCommented = false;
        int columns = 0;
        bool isBlank = false;
    };
    std::vector<CommentedLine> lines;
    const std::vector<LineBlock> blocks = lineBlocks();
    const bool isOneLine = blocks.size() == 1 && blocks.front().first == blocks.front().last;
    bool areAllCommented = true;
    int least = std::numeric_limits<int>::max();
    for (const LineBlock& block : blocks) {
        for (LineIndex index = block.first; index <= block.last; index = index + 1) {
            if (around.isTooLong(index)) {
                continue;
            }
            const SurroundingLine& line = around.line(index);
            CommentedLine found{
                .index = index, .marks = marksFor(*document_, around, line), .columns = around.indentColumns(line)};
            // A comment in JSX is itself where code goes, so it's told by its marks alone.
            if (line.trimmed().starts_with("{/*") && line.trimmed().ends_with("*/}") &&
                around.language(line.start)->hasTags) {
                found.marks = {.open = "{/*", .close = "*/}"};
            }
            if (found.marks.isEmpty()) {
                continue;
            }
            // Blank ones among others go along with them, unless each would be a whole comment about nothing.
            if (line.isBlank() && !isOneLine) {
                if (found.marks.close.empty()) {
                    found.isBlank = true;
                    lines.push_back(std::move(found));
                }
                continue;
            }
            found.isCommented =
                line.trimmed().starts_with(found.marks.open) && line.trimmed().ends_with(found.marks.close);
            areAllCommented = areAllCommented && found.isCommented;
            least = std::min(least, found.columns);
            lines.push_back(std::move(found));
        }
    }
    if (std::ranges::all_of(lines, &CommentedLine::isBlank)) {
        return;
    }
    std::vector<Edit> edits;
    const auto replace = [&](const SurroundingLine& line, std::size_t from, std::size_t until, std::string text) {
        edits.push_back({.range = {.start = line.start + static_cast<std::int64_t>(from),
                                   .end = line.start + static_cast<std::int64_t>(until)},
                         .text = Rope::fromText(std::move(text))});
    };
    for (const auto& [index, marks, isCommented, columns, isBlank] : lines) {
        const SurroundingLine& line = around.line(index);
        if (isBlank) {
            if (!areAllCommented) {
                replace(line, 0, line.text.size(), around.indentText(least) + marks.open);
            }
            continue;
        }
        const std::size_t indent = line.indent();
        const std::size_t end = indent + line.trimmed().size();
        if (areAllCommented) {
            std::size_t opened = indent + marks.open.size();
            opened += opened < end && line.text[opened] == ' ' ? 1 : 0;
            std::size_t closed = end - marks.close.size();
            closed -= !marks.close.empty() && closed > opened && line.text[closed - 1] == ' ' ? 1 : 0;
            const bool isEmpty = opened >= closed;
            replace(line, isEmpty ? 0 : indent, opened, {});
            if (!marks.close.empty()) {
                replace(line, std::max(closed, opened), end, {});
            }
            continue;
        }
        // The marks line up, and a line that's further in keeps the rest of its indentation after them.
        const std::string rest = columns > least ? std::string(static_cast<std::size_t>(columns - least), ' ') : "";
        replace(line, 0, indent, around.indentText(least) + marks.open + std::string(marks.space()) + rest);
        if (!marks.close.empty()) {
            replace(line, end, end, std::string(marks.space()) + marks.close);
        }
    }
    const bool isCaret = copiesWholeLines();
    if (!isCaret) {
        applyIndents(edits, Document::EditKind::Other);
        return;
    }
    // With nothing selected, it's ready for the line below, or for the comment's text in an empty one.
    std::vector<Selection> selections;
    for (const Selection& selection : selections_) {
        const LineIndex index = rope().line(selection.head);
        const bool isBlank = !around.isTooLong(index) && around.line(index).isBlank();
        ByteOffset caret = moved(edits, selection.head, true);
        if (isBlank && isOneLine && !areAllCommented) {
            const Marks marks = marksFor(*document_, around, around.line(index));
            caret = moved(edits, around.line(index).start, false) + around.indentText(least).size() +
                    static_cast<std::int64_t>(marks.open.size() + marks.space().size());
        } else if (index + 1 < LineIndex{rope().lineCount()}) {
            // Straight below where it is once the marks have moved it.
            const ByteOffset start = rope().lineStart(index);
            const std::int64_t added = (caret - moved(edits, start, false)) - (selection.head - start);
            const double x = xInLine(selection.head) + (static_cast<double>(added) * metrics_.cellWidth);
            caret = moved(edits, offsetInLine(index + 1, x), true);
        }
        selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

void DocumentView::toggleBlockComment() {
    document_->endComposing(*this);
    Surroundings around(*document_);
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const LanguageInfo* info = around.language(range.start);
        const bool isJsx = document_->isBetweenJsxTags(range.start);
        const std::string open = isJsx ? "{/*" : std::string(info == nullptr ? "" : info->blockComment.open);
        const std::string close = isJsx ? "*/}" : std::string(info == nullptr ? "" : info->blockComment.close);
        if (open.empty() || (!edits.empty() && edits.back().range.end > range.start)) {
            selections.push_back({.anchor = moved(edits, selection.anchor, true),
                                  .head = moved(edits, selection.head, true),
                                  .goalX = {}});
            continue;
        }
        if (const std::optional<ByteRange> comment = blockCommentAt(range, open, close)) {
            // Another cursor in the same comment has taken its marks off already.
            if (!edits.empty() && comment->start < edits.back().range.end) {
                selections.push_back({.anchor = moved(edits, selection.anchor, true),
                                      .head = moved(edits, selection.head, true),
                                      .goalX = {}});
                continue;
            }
            const auto openLength = static_cast<std::int64_t>(open.size());
            const auto closeLength = static_cast<std::int64_t>(close.size());
            const bool isSpaced =
                comment->length() >= openLength + closeLength + 2 &&
                rope().string({.start = comment->start + openLength, .end = comment->start + openLength + 1}) == " " &&
                rope().string({.start = comment->end - closeLength - 1, .end = comment->end - closeLength}) == " ";
            const std::int64_t space = isSpaced ? 1 : 0;
            const std::vector<Edit> removed = {
                {.range = {.start = comment->start, .end = comment->start + openLength + space}, .text = {}},
                {.range = {.start = comment->end - closeLength - space, .end = comment->end}, .text = {}}};
            selections.push_back({.anchor = moved(removed, selection.anchor, true) + shift,
                                  .head = moved(removed, selection.head, true) + shift,
                                  .goalX = {}});
            for (const Edit& edit : removed) {
                shift -= edit.range.length();
                edits.push_back(edit);
            }
            continue;
        }
        // Selecting whole lines ends at the start of the one below them.
        ByteOffset end = range.end;
        if (!range.isEmpty() && rope().lineStart(rope().line(end)) == end) {
            end = std::max(document_->visibleEnd(rope().line(end) - 1), range.start);
        }
        const Rope opening = Rope::fromText(open);
        const Rope closing = Rope::fromText(close);
        edits.push_back({.range = {.start = range.start, .end = range.start}, .text = opening});
        edits.push_back({.range = {.start = end, .end = end}, .text = closing});
        // A cursor goes inside, to write in it. A selection takes the marks in, so they can be taken off again.
        const std::int64_t both = opening.byteCount() + closing.byteCount();
        const ByteOffset start = range.start + shift + (range.isEmpty() ? opening.byteCount() : 0);
        const ByteOffset last = range.isEmpty() ? start : range.end + shift + both;
        const bool isForward = selection.anchor <= selection.head;
        selections.push_back(isForward ? Selection{.anchor = start, .head = last, .goalX = {}}
                                       : Selection{.anchor = last, .head = start, .goalX = {}});
        shift += both;
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

// The comment that's selected, or that the cursor is in.
std::optional<ByteRange> DocumentView::blockCommentAt(ByteRange range, const std::string& open,
                                                      const std::string& close) const {
    const std::string selected = rope().string(range);
    const std::size_t first = selected.find_first_not_of(" \t\r\n");
    if (first != std::string::npos) {
        const std::size_t last = selected.find_last_not_of(" \t\r\n") + 1;
        const std::string_view inner = std::string_view(selected).substr(first, last - first);
        if (inner.size() >= open.size() + close.size() && inner.starts_with(open) && inner.ends_with(close)) {
            return ByteRange{.start = range.start + static_cast<std::int64_t>(first),
                             .end = range.start + static_cast<std::int64_t>(last)};
        }
    }
    constexpr std::int64_t kSearched = std::int64_t{64} * 1024;
    const ByteOffset from = std::max(range.start - kSearched, ByteOffset{0});
    const auto openLength = static_cast<std::int64_t>(open.size());
    const std::string before = rope().string({.start = from, .end = range.start + openLength - 1});
    const std::size_t start = before.rfind(open);
    if (start == std::string::npos ||
        Surroundings(*document_).lineOf(from + static_cast<std::int64_t>(start)).isBlank()) {
        return std::nullopt;
    }
    const ByteOffset opening = from + static_cast<std::int64_t>(start);
    const std::string after =
        rope().string({.start = opening + openLength, .end = opening + openLength + (2 * kSearched)});
    const std::size_t end = after.find(close);
    if (end == std::string::npos) {
        return std::nullopt;
    }
    const ByteOffset closing =
        opening + openLength + static_cast<std::int64_t>(end) + static_cast<std::int64_t>(close.size());
    // The marks can also be in a string, where they mean nothing.
    Surroundings around(*document_);
    const SurroundingLine& line = around.lineOf(opening);
    const std::size_t mark = line.column(opening) + (open.starts_with('{') && open != "{#" ? 1 : 0);
    const bool isComment = document_->language().isPlainText() || line.kinds[mark] == TextKind::Comment;
    return isComment && closing >= range.end && closing > range.start
               ? std::optional(ByteRange{.start = opening, .end = closing})
               : std::nullopt;
}

} // namespace transom
