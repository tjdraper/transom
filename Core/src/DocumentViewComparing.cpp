#include "TransomCore/DocumentView.h"

#include <algorithm>
#include <cstdint>
#include <optional>
#include <vector>

namespace transom {

std::vector<std::int64_t> DocumentView::lineChangesAtCursors() const {
    std::vector<std::int64_t> found;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const LineIndex first = rope().line(range.start);
        LineIndex last = rope().line(range.end);
        // A selection that ends at the start of a line has none of it. One that goes to the text's end has what was
        // removed there.
        if (last > first && range.end < rope().endOffset() && rope().lineStart(last) == range.end) {
            last = last - 1;
        }
        const std::int64_t from =
            std::max(document_->firstLineChangeReaching(first), found.empty() ? std::int64_t{0} : found.back() + 1);
        for (std::int64_t index = from; index < document_->lineChangeCount(); ++index) {
            if (document_->markedLine(document_->lineChange(index)) > last) {
                break;
            }
            found.push_back(index);
        }
    }
    return found;
}

SearchStep DocumentView::goToLineChange(bool isBackward) {
    commitMarkedText();
    const std::int64_t count = document_->lineChangeCount();
    if (count == 0) {
        return SearchStep::NoneFound;
    }
    const LineIndex line = rope().line(primarySelection().head);
    const auto marked = [&](std::int64_t index) { return document_->markedLine(document_->lineChange(index)); };
    std::int64_t index = document_->firstLineChangeReaching(line);
    if (isBackward) {
        // The one the cursor is in counts only from further down in it.
        const bool isInside = index < count && marked(index) < line;
        index = isInside ? index : index - 1;
    } else if (index < count && marked(index) <= line) {
        ++index;
    }
    const bool isStartingOver = index < 0 || index >= count;
    if (isStartingOver) {
        index = isBackward ? count - 1 : 0;
    }
    const ByteOffset start = rope().lineStart(marked(index));
    setSelection(start, start);
    unfoldAround(start);
    return isStartingOver ? SearchStep::StartedOver : SearchStep::Found;
}

bool DocumentView::putBack(const LineChange& change) {
    commitMarkedText();
    const std::int64_t index = document_->firstLineChangeReaching(change.lines.first);
    if (index >= document_->lineChangeCount() || !(document_->lineChange(index) == change)) {
        return false;
    }
    putBack(std::vector<std::int64_t>{index});
    return true;
}

bool DocumentView::putBackAtCursors() {
    commitMarkedText();
    const std::vector<std::int64_t> found = lineChangesAtCursors();
    putBack(found);
    return !found.empty();
}

void DocumentView::putBack(const std::vector<std::int64_t>& indexes) {
    std::vector<Edit> edits;
    edits.reserve(indexes.size());
    for (const std::int64_t index : indexes) {
        const LineChange change = document_->lineChange(index);
        edits.push_back({.range = document_->bytesOf(change), .text = document_->textBefore(change)});
    }
    if (!edits.empty()) {
        applyEdits(edits, Document::EditKind::Other);
    }
}

} // namespace transom
