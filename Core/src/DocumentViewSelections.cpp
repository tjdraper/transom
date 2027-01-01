#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include "Finding/MatchList.h"

#include <algorithm>
#include <utility>

namespace transom {

SelectionSpan DocumentView::selection(std::int32_t index) const {
    const Selection& selection = selections_[static_cast<std::size_t>(index)];
    return {.anchor = selection.anchor, .head = selection.head};
}

void DocumentView::normalizeSelections() {
    const Selection primary = selections_[static_cast<std::size_t>(primary_)];
    std::ranges::sort(selections_, [](const Selection& left, const Selection& right) {
        return left.range().start < right.range().start ||
               (left.range().start == right.range().start && left.range().end < right.range().end);
    });
    std::vector<Selection> merged;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        if (!merged.empty()) {
            Selection& last = merged.back();
            const ByteRange lastRange = last.range();
            const bool touchesCaret = range.start == lastRange.end && (range.isEmpty() || lastRange.isEmpty());
            if (range.start < lastRange.end || touchesCaret) {
                const bool isForward =
                    lastRange.isEmpty() ? selection.anchor <= selection.head : last.anchor <= last.head;
                const ByteOffset end = std::max(range.end, lastRange.end);
                last = isForward ? Selection{.anchor = lastRange.start, .head = end, .goalX = last.goalX}
                                 : Selection{.anchor = end, .head = lastRange.start, .goalX = last.goalX};
                continue;
            }
        }
        merged.push_back(selection);
    }
    selections_ = std::move(merged);
    primary_ = 0;
    for (std::int32_t index = 0; index < selectionCount(); ++index) {
        const ByteRange range = selections_[static_cast<std::size_t>(index)].range();
        if (range.start <= primary.head && primary.head <= range.end) {
            primary_ = index;
        }
    }
}

namespace {

ByteOffset movedBy(ByteRange removed, std::int64_t inserted, ByteOffset offset) {
    if (offset < removed.end) {
        return offset <= removed.start ? offset : removed.start + std::min(offset - removed.start, inserted);
    }
    // What's typed right at a cursor goes after it.
    return removed.isEmpty() && offset == removed.start ? offset : offset + (inserted - removed.length());
}

} // namespace

void DocumentView::moveSelections(ByteRange removed, std::int64_t inserted) {
    for (Selection& selection : selections_) {
        // One inside the change needs settling even when its offset is the same, since the text there isn't.
        if (selection.range().end > removed.start) {
            selection = {.anchor = movedBy(removed, inserted, selection.anchor),
                         .head = movedBy(removed, inserted, selection.head),
                         .goalX = {}};
            isUnsettled_ = true;
        }
    }
}

void DocumentView::moveWaiting(ByteRange removed, std::int64_t inserted) {
    if (!turns_) {
        return;
    }
    for (Selection& selection : turns_->selections) {
        selection = {.anchor = movedBy(removed, inserted, selection.anchor),
                     .head = movedBy(removed, inserted, selection.head),
                     .goalX = {}};
    }
}

// MARK: Each cursor by itself

void DocumentView::startEachCursor() {
    document_->endComposing(*this);
    turns_ = Turns{.before = selections_, .selections = selections_, .primary = primary_, .current = -1};
    document_->startCollecting();
}

void DocumentView::goToCursor(std::int32_t index) {
    if (!turns_ || index < 0 || std::cmp_greater_equal(index, turns_->selections.size())) {
        return;
    }
    if (turns_->current >= 0) {
        turns_->selections[static_cast<std::size_t>(turns_->current)] = selections_[static_cast<std::size_t>(primary_)];
    }
    turns_->current = index;
    selections_ = {turns_->selections[static_cast<std::size_t>(index)]};
    primary_ = 0;
}

void DocumentView::finishEachCursor() {
    if (!turns_) {
        return;
    }
    goToCursor(turns_->primary);
    const Turns turns = std::exchange(turns_, std::nullopt).value_or(Turns{});
    selections_ = turns.selections;
    primary_ = turns.primary;
    for (Selection& selection : selections_) {
        selection.anchor = rope().boundary(selection.anchor);
        selection.head = rope().boundary(selection.head);
    }
    normalizeSelections();
    document_->finishCollecting(turns.before, selections_);
}

void DocumentView::settleSelections() {
    if (!std::exchange(isUnsettled_, false)) {
        return;
    }
    for (Selection& selection : selections_) {
        selection.anchor = rope().boundary(selection.anchor);
        selection.head = rope().boundary(selection.head);
    }
    normalizeSelections();
}

void DocumentView::takeSelections(const std::vector<Selection>& selections) {
    selections_ = selections;
    primary_ = std::min(primary_, selectionCount() - 1);
}

std::vector<std::pair<DocumentView::Place, DocumentView::Place>> DocumentView::places() const {
    const auto placeOf = [&](ByteOffset offset) {
        const LineIndex line = rope().line(offset);
        return Place{.line = line, .byte = offset - rope().lineStart(line)};
    };
    std::vector<std::pair<Place, Place>> places;
    places.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        places.emplace_back(placeOf(selection.anchor), placeOf(selection.head));
    }
    return places;
}

void DocumentView::takePlaces(const std::vector<std::pair<Place, Place>>& places) {
    const auto offsetOf = [&](const Place& place) {
        // There can be fewer lines, since a carriage return alone only becomes an ending when converted.
        const LineIndex line = std::min(place.line, LineIndex{rope().lineCount() - 1});
        return std::min(rope().lineStart(line) + place.byte, document_->visibleEnd(line));
    };
    selections_.clear();
    for (const auto& [anchor, head] : places) {
        selections_.push_back({.anchor = offsetOf(anchor), .head = offsetOf(head), .goalX = {}});
    }
    isUnsettled_ = false;
    normalizeSelections();
    matches_->settle(rope());
}

void DocumentView::setSelection(ByteOffset anchor, ByteOffset head) {
    const auto clamped = [&](ByteOffset offset) { return std::clamp(offset, ByteOffset{0}, rope().endOffset()); };
    selections_ = {{.anchor = clamped(anchor), .head = clamped(head), .goalX = {}}};
    primary_ = 0;
}

void DocumentView::selectSpans(const std::vector<SelectionSpan>& spans) {
    commitMarkedText();
    if (spans.empty()) {
        return;
    }
    selections_.clear();
    for (const SelectionSpan& span : spans) {
        selections_.push_back({.anchor = std::clamp(span.anchor, ByteOffset{0}, rope().endOffset()),
                               .head = std::clamp(span.head, ByteOffset{0}, rope().endOffset()),
                               .goalX = {}});
    }
    primary_ = selectionCount() - 1;
    normalizeSelections();
}

void DocumentView::addCursor(ByteOffset offset) {
    commitMarkedText();
    const auto existing = std::ranges::find(selections_, Selection{.anchor = offset, .head = offset, .goalX = {}});
    if (existing != selections_.end() && selections_.size() > 1) {
        selections_.erase(existing);
        primary_ = std::min(primary_, selectionCount() - 1);
        return;
    }
    selections_.push_back({.anchor = offset, .head = offset, .goalX = {}});
    primary_ = selectionCount() - 1;
    normalizeSelections();
}

void DocumentView::keepOnlyPrimary() {
    commitMarkedText();
    selections_ = {selections_[static_cast<std::size_t>(primary_)]};
    primary_ = 0;
}

void DocumentView::selectWord(ByteOffset offset) {
    const ByteRange line = document_->lineRange(rope().line(offset));
    if (line.isEmpty()) {
        setSelection(offset, offset);
        return;
    }
    const ByteOffset inside = offset >= line.end ? previousCharacterBoundary(rope(), line.end) : offset;
    const CharacterClass kind = classify(characterAt(rope(), inside).character);
    ByteOffset start = inside;
    while (start > line.start) {
        const ByteOffset previous = previousCharacterBoundary(rope(), start);
        if (classify(characterAt(rope(), previous).character) != kind) {
            break;
        }
        start = previous;
    }
    ByteOffset end = inside;
    while (end < line.end && classify(characterAt(rope(), end).character) == kind) {
        end = nextCharacterBoundary(rope(), end);
    }
    setSelection(start, end);
}

void DocumentView::selectLine(ByteOffset offset) {
    const LineIndex line = rope().line(offset);
    setSelection(rope().lineStart(line), rope().lineStart(line + 1));
}

void DocumentView::selectAll() {
    commitMarkedText();
    selections_ = {{.anchor = {0}, .head = rope().endOffset(), .goalX = {}}};
    primary_ = 0;
}

ByteOffset DocumentView::moved(const Selection& selection, Motion motion) {
    const ByteOffset head = selection.head;
    switch (motion) {
    case Motion::Left:
        return previousCharacterBoundary(rope(), head);
    case Motion::Right:
        return nextCharacterBoundary(rope(), head);
    case Motion::WordLeft:
        return previousWordBoundary(rope(), head);
    case Motion::WordRight:
        return nextWordBoundary(rope(), head);
    case Motion::RowStart: {
        const ByteOffset rowStart = offsetAt(position(head).row, 0);
        const ByteRange line = document_->lineRange(rope().line(head));
        if (rowStart != line.start) {
            return rowStart;
        }
        ByteOffset textStart = line.start;
        while (textStart < line.end && classify(characterAt(rope(), textStart).character) == CharacterClass::Space) {
            textStart = nextCharacterBoundary(rope(), textStart);
        }
        return head == textStart ? line.start : textStart;
    }
    case Motion::RowEnd:
        return offsetAt(position(head).row, 1e15);
    case Motion::DocumentStart:
        return {0};
    case Motion::DocumentEnd:
        return rope().endOffset();
    case Motion::Up:
    case Motion::Down:
        return head;
    }
    return head;
}

void DocumentView::move(Motion motion, bool isExtending) {
    commitMarkedText();
    if (motion == Motion::Up || motion == Motion::Down) {
        moveByRows(motion == Motion::Up ? -1 : 1, isExtending);
        return;
    }
    if (selectsColumns_ && isExtending) {
        extendColumns(motion, 0);
        return;
    }
    const bool isHorizontal = motion == Motion::Left || motion == Motion::Right;
    const bool isForward = motion == Motion::Right || motion == Motion::WordRight || motion == Motion::RowEnd ||
                           motion == Motion::DocumentEnd;
    for (Selection& selection : selections_) {
        const ByteRange range = selection.range();
        if (isHorizontal && !isExtending && !range.isEmpty()) {
            selection.head = isForward ? range.end : range.start;
        } else {
            selection.head = moved(selection, motion);
            if (motion != Motion::DocumentEnd) {
                selection.head = pastFolded(selection.head, isForward);
            }
        }
        selection.goalX.reset();
        if (!isExtending) {
            selection.anchor = selection.head;
        }
    }
    normalizeSelections();
}

void DocumentView::moveByRows(std::int64_t rows, bool isExtending) {
    commitMarkedText();
    if (selectsColumns_ && isExtending) {
        extendColumns(Motion::Down, rows);
        return;
    }
    for (Selection& selection : selections_) {
        const RowPosition from = position(selection.head);
        const double x = selection.goalX.value_or(from.x);
        const std::int64_t target = from.row + rows;
        if (target < 0) {
            selection.head = {0};
        } else if (target >= rowCount()) {
            selection.head = rope().endOffset();
        } else {
            selection.head = offsetAt(target, x);
        }
        selection.goalX = x;
        if (!isExtending) {
            selection.anchor = selection.head;
        }
    }
    normalizeSelections();
}

std::string DocumentView::selectedText() const {
    std::string result;
    for (std::size_t index = 0; index < selections_.size(); ++index) {
        if (index > 0) {
            result.push_back('\n');
        }
        result += rope().string(selections_[index].range());
    }
    return result;
}

} // namespace transom
