#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include "Editing/Surroundings.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <utility>

namespace transom {

namespace {

bool isWord(char32_t character) {
    return classify(character) == CharacterClass::Word && character != 0;
}

} // namespace

ByteRange DocumentView::wordAt(ByteOffset offset) const {
    ByteOffset start = offset;
    while (isWord(characterBefore(rope(), start).character)) {
        start = start - characterBefore(rope(), start).bytes;
    }
    ByteOffset end = offset;
    while (end < rope().endOffset() && isWord(characterAt(rope(), end).character)) {
        end = end + characterAt(rope(), end).bytes;
    }
    return {.start = start, .end = end};
}

// Forgets the last search when the selections aren't the ones it left.
void DocumentView::startOccurrences() {
    if (occurrences_.all == selections_ && !occurrences_.text.empty()) {
        return;
    }
    const Selection& primary = selections_[static_cast<std::size_t>(primary_)];
    occurrences_ = {
        .text = rope().string(primary.range()), .isWholeWords = false, .added = selections_, .all = selections_};
}

std::optional<Selection> DocumentView::nextOccurrence(ByteOffset from, ByteOffset until) const {
    const std::string& text = occurrences_.text;
    const auto length = static_cast<std::int64_t>(text.size());
    constexpr std::int64_t kPiece = std::int64_t{1024} * 1024;
    for (ByteOffset start = from; start < until; start = start + kPiece) {
        const std::string piece = rope().string({.start = start, .end = std::min(start + kPiece + length - 1, until)});
        for (std::size_t found = piece.find(text); found != std::string::npos; found = piece.find(text, found + 1)) {
            const ByteOffset place = start + static_cast<std::int64_t>(found);
            const bool isWhole =
                !isWord(characterBefore(rope(), place).character) &&
                (place + length >= rope().endOffset() || !isWord(characterAt(rope(), place + length).character));
            const Selection next{.anchor = place, .head = place + length, .goalX = {}};
            const bool isTaken = std::ranges::any_of(selections_, [&](const Selection& selection) {
                return selection.range().start < next.head && place < selection.range().end;
            });
            if ((isWhole || !occurrences_.isWholeWords) && !isTaken) {
                return next;
            }
        }
    }
    return std::nullopt;
}

bool DocumentView::addNextOccurrence() {
    commitMarkedText();
    if (copiesWholeLines()) {
        for (Selection& selection : selections_) {
            const ByteRange word = wordAt(selection.head);
            selection = {.anchor = word.start, .head = word.end, .goalX = {}};
        }
        normalizeSelections();
        startOccurrences();
        occurrences_.isWholeWords = true;
        return !occurrences_.text.empty();
    }
    startOccurrences();
    if (occurrences_.text.empty()) {
        return false;
    }
    const ByteOffset from = occurrences_.added.back().range().end;
    std::optional<Selection> next = nextOccurrence(from, rope().endOffset());
    if (!next) {
        next = nextOccurrence({0}, from);
    }
    if (!next) {
        return false;
    }
    selections_.push_back(*next);
    primary_ = selectionCount() - 1;
    normalizeSelections();
    occurrences_.added.push_back(*next);
    occurrences_.all = selections_;
    return true;
}

void DocumentView::removeLastOccurrence() {
    commitMarkedText();
    startOccurrences();
    if (occurrences_.added.size() < 2) {
        return;
    }
    const Selection last = occurrences_.added.back();
    occurrences_.added.pop_back();
    std::erase(selections_, last);
    const auto previous = std::ranges::find(selections_, occurrences_.added.back());
    primary_ =
        previous == selections_.end() ? 0 : static_cast<std::int32_t>(std::distance(selections_.begin(), previous));
    occurrences_.all = selections_;
}

void DocumentView::selectAllOccurrences() {
    commitMarkedText();
    if (copiesWholeLines()) {
        addNextOccurrence();
    }
    startOccurrences();
    if (occurrences_.text.empty()) {
        return;
    }
    std::vector<Selection> found = selections_;
    ByteOffset from{0};
    while (const std::optional<Selection> next = nextOccurrence(from, rope().endOffset())) {
        found.push_back(*next);
        from = next->head;
    }
    selections_ = std::move(found);
    normalizeSelections();
    occurrences_.added = selections_;
    occurrences_.all = selections_;
}

void DocumentView::addCursorsToLineEnds() {
    commitMarkedText();
    std::vector<Selection> ends;
    for (const Selection& selection : selections_) {
        const LineBlock lines = linesOf(selection);
        for (LineIndex line = lines.first; line <= lines.last; line = line + 1) {
            if (folded_.isHidden(line)) {
                continue;
            }
            const ByteOffset end = document_->visibleEnd(line);
            ends.push_back({.anchor = end, .head = end, .goalX = {}});
        }
    }
    selections_ = std::move(ends);
    primary_ = selectionCount() - 1;
    normalizeSelections();
}

void DocumentView::addCursorOnNextRow(bool isAbove) {
    commitMarkedText();
    if (!rowCursors_.empty() && rowCursors_.back().after == selections_ && rowCursors_.back().isAbove != isAbove) {
        takeSelections(rowCursors_.back().before);
        primary_ = rowCursors_.back().isAbove ? 0 : selectionCount() - 1;
        rowCursors_.pop_back();
        return;
    }
    if (rowCursors_.empty() || rowCursors_.back().after != selections_) {
        rowCursors_.clear();
    }
    RowCursors added{.before = selections_, .after = {}, .isAbove = isAbove};
    const Selection edge = isAbove ? selections_.front() : selections_.back();
    const RowPosition from = position(edge.head);
    const double x = edge.goalX.value_or(from.x);
    const RowPosition other = position(edge.anchor);
    const std::int64_t row = from.row + (isAbove ? -1 : 1);
    if (row < 0 || row >= rowCount()) {
        return;
    }
    const ByteOffset head = offsetAt(row, x);
    // A selection in one row is copied to the next, as wide as it is.
    const bool isInRow = other.row == from.row && edge.anchor != edge.head;
    selections_.push_back({.anchor = isInRow ? offsetAt(row, other.x) : head, .head = head, .goalX = x});
    primary_ = selectionCount() - 1;
    normalizeSelections();
    added.after = selections_;
    rowCursors_.push_back(std::move(added));
}

void DocumentView::selectColumns(RowPosition from, RowPosition until) {
    commitMarkedText();
    const std::int64_t last = rowCount() - 1;
    from.row = std::clamp<std::int64_t>(from.row, 0, last);
    until.row = std::clamp<std::int64_t>(until.row, 0, last);
    std::vector<Selection> rows;
    const std::int64_t step = from.row <= until.row ? 1 : -1;
    for (std::int64_t row = from.row;; row += step) {
        rows.push_back({.anchor = offsetAt(row, from.x), .head = offsetAt(row, until.x), .goalX = until.x});
        if (row == until.row) {
            break;
        }
    }
    // Rows too short to reach the rectangle are left out, unless all of them are.
    const auto isEmpty = [](const Selection& selection) { return selection.range().isEmpty(); };
    if (!std::ranges::all_of(rows, isEmpty)) {
        std::erase_if(rows, isEmpty);
    }
    selections_ = std::move(rows);
    primary_ = selectionCount() - 1;
    normalizeSelections();
    columnsFrom_ = from;
    columnsUntil_ = until;
    columnSelections_ = selections_;
}

void DocumentView::setSelectsColumns(bool selectsColumns) {
    selectsColumns_ = selectsColumns;
    if (!selectsColumns && selections_.size() > 1) {
        keepOnlyPrimary();
    }
}

void DocumentView::extendColumns(Motion motion, std::int64_t rows) {
    if (columnSelections_ != selections_) {
        const Selection& primary = selections_[static_cast<std::size_t>(primary_)];
        columnsFrom_ = position(primary.anchor);
        columnsUntil_ = position(primary.head);
    }
    RowPosition until = columnsUntil_;
    const double widest = metrics_.wrapWidth > 0 ? metrics_.wrapWidth : contentWidth();
    switch (motion) {
    case Motion::Left:
        until.x = std::max(until.x - metrics_.cellWidth, 0.0);
        break;
    case Motion::Right:
        until.x = std::min(until.x + metrics_.cellWidth, widest);
        break;
    case Motion::RowStart:
        until.x = 0;
        break;
    case Motion::RowEnd:
        until.x = position(offsetAt(until.row, widest)).x;
        break;
    default:
        until.row += rows;
        break;
    }
    selectColumns(columnsFrom_, until);
}

BracketPair DocumentView::bracketsAtCursor() const {
    const Selection& primary = selections_[static_cast<std::size_t>(primary_)];
    if (!primary.range().isEmpty() || document_->language().isPlainText()) {
        return {};
    }
    const ByteOffset head = primary.head;
    const auto kindAt = [&](ByteOffset offset) {
        const bool isInText = offset >= ByteOffset{0} && offset < rope().endOffset();
        const char32_t character = isInText ? characterAt(rope(), offset).character : 0;
        return character < 0x80 ? bracketKind(static_cast<char>(character)) : std::nullopt;
    };
    const std::optional<BracketKind> next = kindAt(head);
    const std::optional<BracketKind> previous = kindAt(head - 1);
    // The one the cursor is outside of comes first, as between the two of `)(`.
    ByteOffset place = head;
    if (!(next && next->isOpening) && previous && (!previous->isOpening || !next)) {
        place = head - 1;
    } else if (!next) {
        return {};
    }
    const std::optional<ByteOffset> other = Surroundings(*document_).matchingBracket(place);
    return other ? BracketPair{.isFound = true, .first = place, .second = *other} : BracketPair{};
}

void DocumentView::moveToMatchingBracket(bool isExtending) {
    commitMarkedText();
    const Selection primary = selections_[static_cast<std::size_t>(primary_)];
    selections_ = {{.anchor = primary.head, .head = primary.head, .goalX = {}}};
    primary_ = 0;
    const BracketPair pair = bracketsAtCursor();
    if (!pair.isFound) {
        selections_ = {primary};
        return;
    }
    // From outside one to outside the other, and from inside to inside.
    const bool isBeforeFirst = pair.first == primary.head;
    const ByteOffset head = isBeforeFirst ? pair.second + 1 : pair.second;
    selections_ = {{.anchor = isExtending ? primary.anchor : head, .head = head, .goalX = {}}};
}

} // namespace transom
