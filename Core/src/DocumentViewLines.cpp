#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include "Editing/Indenter.h"
#include "Editing/Surroundings.h"

#include <algorithm>
#include <cstdint>
#include <limits>
#include <optional>
#include <ranges>
#include <string>
#include <utility>

namespace transom {

DocumentView::LineBlock DocumentView::linesOf(const Selection& selection) const {
    const ByteRange range = selection.range();
    const LineIndex first = rope().line(range.start);
    const LineIndex last = rope().line(range.end);
    // Selecting whole lines ends at the start of the one below them.
    const bool endsAtStart = last > first && rope().lineStart(last) == range.end;
    return {.first = first, .last = folded_.lastHiddenAfter(endsAtStart ? last - 1 : last)};
}

std::vector<DocumentView::LineBlock> DocumentView::lineBlocks() const {
    std::vector<LineBlock> blocks;
    for (const Selection& selection : selections_) {
        const LineBlock lines = linesOf(selection);
        if (!blocks.empty() && lines.first <= blocks.back().last + 1) {
            blocks.back().last = std::max(blocks.back().last, lines.last);
        } else {
            blocks.push_back(lines);
        }
    }
    return blocks;
}

double DocumentView::xInLine(ByteOffset offset) const {
    return measureWidth(rope(), {.start = rope().lineStart(rope().line(offset)), .end = offset}, 0, metrics_);
}

ByteOffset DocumentView::offsetInLine(LineIndex line, double x) const {
    return offsetAtWidth(rope(), {.start = rope().lineStart(line), .end = document_->visibleEnd(line)}, 0, x, metrics_);
}

void DocumentView::duplicate() {
    document_->endComposing(*this);
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    std::optional<LineIndex> duplicated;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const LineIndex line = rope().line(range.start);
        ByteOffset place = range.end;
        Rope copy = rope().slice(range);
        if (range.isEmpty()) {
            place = document_->visibleEnd(folded_.lastHiddenAfter(line));
            copy = newline().replacing({.start = newline().endOffset(), .end = newline().endOffset()},
                                       rope().slice({.start = rope().lineStart(line), .end = place}));
        }
        // Two cursors in one line make one copy, and both go to it.
        if (!range.isEmpty() || duplicated != line) {
            shift += copy.byteCount();
            edits.push_back({.range = {.start = place, .end = place}, .text = copy});
        }
        duplicated = range.isEmpty() ? std::optional(line) : std::nullopt;
        selections.push_back({.anchor = selection.anchor + shift, .head = selection.head + shift, .goalX = {}});
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

void DocumentView::removeLines() {
    document_->endComposing(*this);
    const std::vector<LineBlock> blocks = lineBlocks();
    std::vector<Edit> edits;
    for (const LineBlock& block : blocks) {
        ByteRange range{.start = rope().lineStart(block.first), .end = rope().lineStart(block.last + 1)};
        const bool isLast = block.last + 1 >= LineIndex{rope().lineCount()};
        if (isLast) {
            range.end = rope().endOffset();
            if (block.first > LineIndex{0}) {
                range.start = document_->visibleEnd(block.first - 1);
            }
        }
        edits.push_back({.range = range, .text = {}});
    }
    std::vector<Selection> selections;
    auto block = blocks.begin();
    for (const Selection& selection : selections_) {
        while (std::next(block) != blocks.end() && std::next(block)->first <= linesOf(selection).first) {
            ++block;
        }
        const double x = xInLine(selection.head);
        const bool isLast = block->last + 1 >= LineIndex{rope().lineCount()};
        const LineIndex next = isLast ? std::max(block->first - 1, LineIndex{0}) : block->last + 1;
        const ByteOffset caret = moved(edits, offsetInLine(next, x), true);
        selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

void DocumentView::moveLines(bool isUp) {
    document_->endComposing(*this);
    const std::vector<LineBlock> blocks = lineBlocks();
    const bool isAtEdge =
        isUp ? blocks.front().first == LineIndex{0} : blocks.back().last + 1 >= LineIndex{rope().lineCount()};
    if (isAtEdge) {
        return;
    }
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    auto selection = selections_.begin();
    for (const LineBlock& block : blocks) {
        // The line beside the block goes to its other side, each keeping the ending it's beside.
        const LineIndex neighbor = isUp ? block.first - 1 : block.last + 1;
        const ByteRange text{.start = rope().lineStart(neighbor), .end = document_->visibleEnd(neighbor)};
        const ByteOffset start = rope().lineStart(block.first);
        const ByteOffset end = document_->visibleEnd(block.last);
        const Rope moving = rope().slice(text);
        std::int64_t distance = 0;
        if (isUp) {
            const Rope ending = rope().slice({.start = text.end, .end = start});
            edits.push_back({.range = {.start = text.start, .end = start}, .text = {}});
            edits.push_back(
                {.range = {.start = end, .end = end},
                 .text = ending.replacing({.start = ending.endOffset(), .end = ending.endOffset()}, moving)});
            distance = text.start - start;
        } else {
            const Rope ending = rope().slice({.start = end, .end = text.start});
            const Rope above = moving.replacing({.start = moving.endOffset(), .end = moving.endOffset()}, ending);
            edits.push_back({.range = {.start = start, .end = start}, .text = above});
            edits.push_back({.range = {.start = end, .end = text.end}, .text = {}});
            distance = above.byteCount();
        }
        for (; selection != selections_.end() && linesOf(*selection).first <= block.last; ++selection) {
            // A selection of whole lines goes on ending at the start of a line, when there still is one.
            const auto carried = [&](ByteOffset offset) { return std::min(offset + distance, rope().endOffset()); };
            selections.push_back({.anchor = carried(selection->anchor), .head = carried(selection->head), .goalX = {}});
        }
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

void DocumentView::joinLines() {
    document_->endComposing(*this);
    Surroundings around(*document_);
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    const LineIndex end{rope().lineCount()};
    for (const Selection& selection : selections_) {
        const LineBlock block = linesOf(selection);
        const LineIndex last = selection.range().isEmpty() ? block.first + 1 : std::max(block.last, block.first);
        std::optional<ByteOffset> joined;
        for (LineIndex index = block.first; index < last && index + 1 < end; index = index + 1) {
            if (around.isTooLong(index) || around.isTooLong(index + 1)) {
                continue;
            }
            const SurroundingLine& upper = around.line(index);
            const SurroundingLine& lower = around.line(index + 1);
            const std::string_view left =
                std::string_view(upper.text).substr(0, upper.text.find_last_not_of(" \t") + 1);
            std::string_view right = std::string_view(lower.text).substr(lower.indent());
            const LanguageInfo* info = around.language(upper.start);
            // Two comments become one.
            const bool areComments = info != nullptr && !info->lineComment.empty() && !left.empty() &&
                                     upper.kinds[left.size() - 1] == TextKind::Comment &&
                                     right.starts_with(info->lineComment);
            if (areComments) {
                right.remove_prefix(info->lineComment.size());
                right.remove_prefix(std::min(right.find_first_not_of(" \t"), right.size()));
            }
            const ByteRange range{.start =
                                      left.empty() ? upper.start : upper.start + static_cast<std::int64_t>(left.size()),
                                  .end = lower.end() - static_cast<std::int64_t>(right.size())};
            // Another cursor nearby has joined these already.
            if (!edits.empty() && edits.back().range.end > range.start) {
                continue;
            }
            const std::string between =
                left.empty() ? lower.text.substr(0, lower.indent()) : std::string(spaceBetween(left, right));
            joined = range.start + shift;
            edits.push_back({.range = range, .text = Rope::fromText(between)});
            shift += static_cast<std::int64_t>(between.size()) - range.length();
        }
        if (selection.range().isEmpty()) {
            const ByteOffset caret = joined.value_or(moved(edits, selection.head, false));
            selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
        } else {
            selections.push_back({.anchor = moved(edits, selection.anchor, false),
                                  .head = moved(edits, selection.head, false),
                                  .goalX = {}});
        }
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

void DocumentView::indentLines() {
    changeIndentation(1);
}

void DocumentView::outdentLines() {
    changeIndentation(-1);
}

void DocumentView::changeIndentation(int steps) {
    document_->endComposing(*this);
    Surroundings around(*document_);
    std::vector<Edit> edits;
    for (const LineBlock& block : lineBlocks()) {
        for (LineIndex index = block.first; index <= block.last; index = index + 1) {
            const ByteOffset start = rope().lineStart(index);
            ByteOffset end = start;
            const ByteOffset lineEnd = document_->visibleEnd(index);
            while (end < lineEnd && classify(characterAt(rope(), end).character) == CharacterClass::Space &&
                   characterAt(rope(), end).bytes == 1) {
                end = end + 1;
            }
            const std::string current = rope().string({.start = start, .end = end});
            const bool isBlank = end == lineEnd;
            if (isBlank && (steps > 0 || current.empty())) {
                continue;
            }
            const int columns = around.width(current) + (steps * document_->indentation().columns);
            edits.push_back({.range = {.start = start, .end = end},
                             .text = Rope::fromText(around.indentText(std::max(columns, 0)))});
        }
    }
    applyIndents(edits, Document::EditKind::Other);
}

// A cursor stays at its text, and a selection that starts a line goes on doing so.
void DocumentView::applyIndents(const std::vector<Edit>& edits, Document::EditKind kind) {
    std::vector<Selection> selections = selections_;
    const auto movedWithText = [&](ByteOffset offset, bool startsSelection) {
        const auto edit = std::ranges::find_if(
            edits, [&](const Edit& each) { return each.range.start <= offset && offset <= each.range.end; });
        if (edit == edits.end()) {
            return moved(edits, offset, true);
        }
        const ByteOffset start = moved(edits, edit->range.start, false);
        const std::int64_t length = edit->text.byteCount();
        const std::int64_t grown = length - edit->range.length();
        const bool isAtStart = startsSelection && offset == edit->range.start;
        return isAtStart ? start : start + std::clamp<std::int64_t>((offset - edit->range.start) + grown, 0, length);
    };
    for (Selection& selection : selections) {
        const ByteRange range = selection.range();
        const bool isForward = selection.anchor <= selection.head;
        const ByteOffset start = movedWithText(range.start, !range.isEmpty());
        const ByteOffset end = range.isEmpty() ? start : movedWithText(range.end, true);
        selection = isForward ? Selection{.anchor = start, .head = end, .goalX = {}}
                              : Selection{.anchor = end, .head = start, .goalX = {}};
    }
    applyEdits(edits, std::move(selections), kind);
}

void DocumentView::autoIndentLines() {
    document_->endComposing(*this);
    Surroundings around(*document_);
    Indenter indenter(*document_, around);
    std::vector<Edit> edits;
    for (const LineBlock& block : lineBlocks()) {
        for (LineIndex index = block.first; index <= block.last; index = index + 1) {
            if (around.isTooLong(index)) {
                continue;
            }
            const SurroundingLine& line = around.line(index);
            const LanguageInfo* info = around.language(line.start + static_cast<std::int64_t>(line.indent()));
            // What's inside a string of several lines is its text.
            const bool isInString = !line.isBlank() && line.kinds[line.indent()] == TextKind::String &&
                                    line.text.find_first_of("'\"`") != line.indent();
            if (info == nullptr || info->indentationMatters || info->id == "markdown" || line.isBlank() || isInString) {
                continue;
            }
            const int columns = indenter.expected(index);
            around.assumeIndent(index, columns);
            const std::string indent = around.indentText(columns);
            if (indent != std::string_view(line.text).substr(0, line.indent())) {
                edits.push_back(
                    {.range = {.start = line.start, .end = line.start + static_cast<std::int64_t>(line.indent())},
                     .text = Rope::fromText(indent)});
            }
        }
    }
    applyIndents(edits, Document::EditKind::Other);
}

// Indents whole lines as they belong above a line, with each staying as it is beside the others.
std::string DocumentView::atLevelOf(const std::string& lines, LineIndex index) const {
    Surroundings around(*document_);
    Indenter indenter(*document_, around);
    const SurroundingLine* above = indenter.lineAbove(index);
    const LanguageInfo* info = around.isTooLong(index) ? nullptr : around.language(rope().lineStart(index));
    const std::size_t first = lines.find_first_not_of(" \t");
    if (info == nullptr || above == nullptr || info->indentationMatters || info->brackets.empty() ||
        info->id == "markdown" || first == std::string::npos || lines[first] == '\r' || lines[first] == '\n') {
        return lines;
    }
    const std::string_view leading = std::string_view(lines).substr(0, first);
    const int columns = around.width(leading);
    if (columns == around.indentColumns(around.line(index)) || above->kinds[above->indent()] != TextKind::Code) {
        return lines;
    }
    const int shift = indenter.after(above->end()) - columns;
    std::string result;
    for (std::string_view rest = lines; !rest.empty();) {
        const std::string_view line = rest.substr(0, rest.find('\n') + 1);
        const std::size_t indent = line.find_first_not_of(" \t");
        const bool isBlank = line[indent] == '\r' || line[indent] == '\n';
        result += isBlank ? "" : around.indentText(std::max(around.width(line.substr(0, indent)) + shift, 0));
        result += line.substr(isBlank ? 0 : indent);
        rest.remove_prefix(line.size());
    }
    return result;
}

// Moves the lines of a piece of code by as much as its first line moves.
std::string DocumentView::indentedForPasting(const std::string& text, const Selection& selection) const {
    const ByteRange range = selection.range();
    Surroundings around(*document_);
    const LineIndex index = document_->lineOf(range.start);
    const LanguageInfo* info = around.isTooLong(index) ? nullptr : around.language(range.start);
    if (info == nullptr || info->id == "markdown" || text.find('\n') == std::string::npos ||
        around.kindAt(range.start) != TextKind::Code) {
        return text;
    }
    std::vector<std::string_view> lines;
    for (std::string_view rest = text;;) {
        const std::size_t end = rest.find('\n');
        lines.push_back(rest.substr(0, end));
        if (end == std::string_view::npos) {
            break;
        }
        rest.remove_prefix(end + 1);
    }
    const auto indentOf = [](std::string_view line) { return std::min(line.find_first_not_of(" \t"), line.size()); };
    const auto isBlank = [&](std::string_view line) {
        return line.find_first_not_of(" \t\r") == std::string_view::npos;
    };
    const auto columnsOf = [&](std::string_view line) { return around.width(line.substr(0, indentOf(line))); };
    std::optional<int> least;
    std::string_view lastLine;
    for (const std::string_view line : lines | std::views::drop(1)) {
        if (!isBlank(line)) {
            least = std::min(least.value_or(std::numeric_limits<int>::max()), columnsOf(line));
            lastLine = line;
        }
    }
    if (!least) {
        return text;
    }
    const SurroundingLine& line = around.line(index);
    const std::string_view before = std::string_view(line.text).substr(0, line.column(range.start));
    const bool isAtLineStart = before.find_first_not_of(" \t") == std::string_view::npos;
    const std::string_view first = lines.front();
    const std::size_t firstIndent = indentOf(first);
    // Copied from inside a line, the first one has lost its indentation. The others tell what it was.
    int from = columnsOf(first);
    if (firstIndent == 0) {
        const std::size_t end = first.find_last_not_of(" \t\r");
        const bool opens =
            end != std::string_view::npos && std::string_view("({[").find(first[end]) != std::string_view::npos;
        const std::optional<BracketKind> last = bracketKind(lastLine[indentOf(lastLine)]);
        const bool isClosed = last && !last->isOpening;
        from = isClosed ? columnsOf(lastLine) : *least - (opens ? document_->indentation().columns : 0);
        from = std::max(from, 0);
    }
    int target = around.indentColumns(line);
    if (isAtLineStart) {
        target = line.isBlank() && before.empty() && !info->indentationMatters
                     ? Indenter(*document_, around).expected(index)
                     : around.width(before);
    }
    const int shift = target - from;
    std::string result;
    if (isAtLineStart) {
        result = around.indentText(std::max(target - around.width(before), 0));
        result += first.substr(firstIndent);
    } else {
        result = first;
    }
    for (const std::string_view next : lines | std::views::drop(1)) {
        result += '\n';
        result += isBlank(next) ? std::string(next)
                                : around.indentText(std::max(columnsOf(next) + shift, 0)) +
                                      std::string(next.substr(indentOf(next)));
    }
    return result;
}

void DocumentView::toggleCase() {
    document_->endComposing(*this);
    if (copiesWholeLines()) {
        std::vector<Selection> words;
        for (const Selection& selection : selections_) {
            const ByteRange word = wordAt(selection.head);
            words.push_back({.anchor = word.start, .head = word.end, .goalX = {}});
        }
        selections_ = std::move(words);
        normalizeSelections();
    }
    // Uppercase, unless everything is already.
    const auto changed = [&](bool isLower) {
        std::vector<Edit> edits;
        for (const Selection& selection : selections_) {
            const std::string text = rope().string(selection.range());
            std::string result;
            bool isEscaped = false;
            for (std::size_t offset = 0; offset < text.size();) {
                const DecodedCharacter decoded =
                    decodeUtf8(text.data() + offset, static_cast<std::int64_t>(text.size() - offset));
                const char32_t character = isLower ? lowercase(decoded.character) : uppercase(decoded.character);
                // The `n` of a `\n` has to stay one, and bytes that aren't text stay as they are.
                if (isEscaped || character == decoded.character) {
                    result += text.substr(offset, static_cast<std::size_t>(decoded.bytes));
                } else {
                    appendUtf8(result, character);
                }
                isEscaped = decoded.character == '\\' && !isEscaped;
                offset += static_cast<std::size_t>(decoded.bytes);
            }
            if (result != text) {
                edits.push_back({.range = selection.range(), .text = Rope::fromText(result)});
            }
        }
        return edits;
    };
    std::vector<Edit> edits = changed(false);
    if (edits.empty()) {
        edits = changed(true);
    }
    // A letter can take up more bytes in one case, so a selection's end is where its own text ends.
    std::vector<Selection> selections;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const ByteOffset start = moved(edits, range.start, false);
        const ByteOffset end = moved(edits, range.end, false);
        selections.push_back(selection.anchor <= selection.head ? Selection{.anchor = start, .head = end, .goalX = {}}
                                                                : Selection{.anchor = end, .head = start, .goalX = {}});
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

} // namespace transom
