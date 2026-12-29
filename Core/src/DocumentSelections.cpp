#include "TransomCore/Document.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <utility>

namespace transom {

SelectionSpan Document::selection(std::int32_t index) const {
    const Selection& selection = selections_[static_cast<std::size_t>(index)];
    return {.anchor = selection.anchor, .head = selection.head};
}

void Document::normalizeSelections() {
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

void Document::setSelection(ByteOffset anchor, ByteOffset head) {
    const auto clamped = [&](ByteOffset offset) { return std::clamp(offset, ByteOffset{0}, text_.endOffset()); };
    selections_ = {{.anchor = clamped(anchor), .head = clamped(head), .goalX = {}}};
    primary_ = 0;
}

void Document::addCursor(ByteOffset offset) {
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

void Document::addCursorOnNextRow(bool isAbove) {
    commitMarkedText();
    const Selection& edge = isAbove ? selections_.front() : selections_.back();
    const RowPosition from = position(edge.head);
    const double x = edge.goalX.value_or(from.x);
    const std::int64_t row = from.row + (isAbove ? -1 : 1);
    if (row < 0 || row >= rowCount()) {
        return;
    }
    const ByteOffset offset = offsetAt(row, x);
    selections_.push_back({.anchor = offset, .head = offset, .goalX = x});
    primary_ = selectionCount() - 1;
    normalizeSelections();
}

void Document::keepOnlyPrimary() {
    commitMarkedText();
    selections_ = {selections_[static_cast<std::size_t>(primary_)]};
    primary_ = 0;
}

void Document::selectWord(ByteOffset offset) {
    const ByteRange line = lineRange(text_.line(offset));
    if (line.isEmpty()) {
        setSelection(offset, offset);
        return;
    }
    const ByteOffset inside = offset >= line.end ? previousCharacterBoundary(text_, line.end) : offset;
    const CharacterClass kind = classify(characterAt(text_, inside).character);
    ByteOffset start = inside;
    while (start > line.start) {
        const ByteOffset previous = previousCharacterBoundary(text_, start);
        if (classify(characterAt(text_, previous).character) != kind) {
            break;
        }
        start = previous;
    }
    ByteOffset end = inside;
    while (end < line.end && classify(characterAt(text_, end).character) == kind) {
        end = nextCharacterBoundary(text_, end);
    }
    setSelection(start, end);
}

void Document::selectLine(ByteOffset offset) {
    const LineIndex line = text_.line(offset);
    setSelection(text_.lineStart(line), text_.lineStart(line + 1));
}

void Document::selectAll() {
    commitMarkedText();
    selections_ = {{.anchor = {0}, .head = text_.endOffset(), .goalX = {}}};
    primary_ = 0;
}

ByteOffset Document::moved(const Selection& selection, Motion motion) {
    const ByteOffset head = selection.head;
    switch (motion) {
    case Motion::Left:
        return previousCharacterBoundary(text_, head);
    case Motion::Right:
        return nextCharacterBoundary(text_, head);
    case Motion::WordLeft:
        return previousWordBoundary(text_, head);
    case Motion::WordRight:
        return nextWordBoundary(text_, head);
    case Motion::RowStart: {
        const ByteOffset rowStart = offsetAt(position(head).row, 0);
        const ByteRange line = lineRange(text_.line(head));
        if (rowStart != line.start) {
            return rowStart;
        }
        ByteOffset textStart = line.start;
        while (textStart < line.end && classify(characterAt(text_, textStart).character) == CharacterClass::Space) {
            textStart = nextCharacterBoundary(text_, textStart);
        }
        return head == textStart ? line.start : textStart;
    }
    case Motion::RowEnd:
        return offsetAt(position(head).row, 1e15);
    case Motion::DocumentStart:
        return {0};
    case Motion::DocumentEnd:
        return text_.endOffset();
    case Motion::Up:
    case Motion::Down:
        return head;
    }
    return head;
}

void Document::move(Motion motion, bool isExtending) {
    commitMarkedText();
    if (motion == Motion::Up || motion == Motion::Down) {
        moveByRows(motion == Motion::Up ? -1 : 1, isExtending);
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
        }
        selection.goalX.reset();
        if (!isExtending) {
            selection.anchor = selection.head;
        }
    }
    normalizeSelections();
}

void Document::moveByRows(std::int64_t rows, bool isExtending) {
    commitMarkedText();
    for (Selection& selection : selections_) {
        const RowPosition from = position(selection.head);
        const double x = selection.goalX.value_or(from.x);
        const std::int64_t target = from.row + rows;
        if (target < 0) {
            selection.head = {0};
        } else if (target >= rowCount()) {
            selection.head = text_.endOffset();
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

std::string Document::selectedText() const {
    std::string result;
    for (std::size_t index = 0; index < selections_.size(); ++index) {
        if (index > 0) {
            result.push_back('\n');
        }
        result += text_.string(selections_[index].range());
    }
    return result;
}

} // namespace transom
