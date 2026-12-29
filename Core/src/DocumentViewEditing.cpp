#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <iterator>
#include <string_view>
#include <utility>

namespace transom {

namespace {

bool contains(std::string_view text, char character) {
    return text.find(character) != std::string_view::npos;
}

} // namespace

void DocumentView::applyEdits(const std::vector<Edit>& edits, std::vector<Selection> selections,
                              Document::EditKind kind) {
    Document::Transaction transaction{
        .changes = {}, .selectionsBefore = selections_, .selectionsAfter = {}, .kind = kind, .keepsLines = false};
    std::int64_t shift = 0;
    for (const auto& [range, inserted] : edits) {
        const ByteRange current{.start = range.start + shift, .end = range.end + shift};
        if (!current.isEmpty() || inserted.byteCount() > 0) {
            transaction.changes.push_back(
                {.start = current.start, .removed = rope().slice(current), .inserted = inserted});
            document_->edit(current, inserted, this);
        }
        shift += inserted.byteCount() - range.length();
    }
    selections_ = std::move(selections);
    primary_ = std::min(primary_, selectionCount() - 1);
    normalizeSelections();
    transaction.selectionsAfter = selections_;
    document_->settleViews();
    if (!transaction.changes.empty()) {
        document_->record(std::move(transaction));
        return;
    }
    // Typing over a closing bracket only moves the cursor, and what's typed next still belongs with it.
    std::vector<Document::Transaction>& undo = document_->undo_;
    if (kind == Document::EditKind::Typing && !undo.empty() &&
        undo.back().selectionsAfter == transaction.selectionsBefore) {
        undo.back().selectionsAfter = selections_;
    }
}

void DocumentView::applyEdits(const std::vector<Edit>& edits, Document::EditKind kind) {
    std::vector<Selection> selections = selections_;
    for (Selection& selection : selections) {
        const bool isCaret = selection.anchor == selection.head;
        const bool isForward = selection.anchor < selection.head;
        selection = {.anchor = moved(edits, selection.anchor, isCaret || isForward),
                     .head = moved(edits, selection.head, isCaret || !isForward),
                     .goalX = {}};
    }
    applyEdits(edits, std::move(selections), kind);
}

ByteOffset DocumentView::moved(const std::vector<Edit>& edits, ByteOffset offset, bool isAfterInserted) {
    std::int64_t shift = 0;
    for (const auto& [range, inserted] : edits) {
        if (range.start > offset || (range.start == offset && !isAfterInserted)) {
            break;
        }
        if (offset < range.end) {
            // What it was in is gone, so it goes as far into what took its place.
            return range.start + shift + std::min(offset - range.start, inserted.byteCount());
        }
        shift += inserted.byteCount() - range.length();
    }
    return offset + shift;
}

void DocumentView::insertText(const std::string& text) {
    document_->endComposing(*this);
    const Rope inserted = Rope::fromText(text);
    std::vector<std::string> parts;
    if (selections_.size() > 1 && contains(text, '\n')) {
        std::size_t start = 0;
        for (std::size_t end = text.find('\n'); end != std::string::npos; end = text.find('\n', start)) {
            parts.push_back(text.substr(start, end - start));
            start = end + 1;
        }
        parts.push_back(text.substr(start));
    }
    // As many lines as cursors came from copying several selections, so each gets its own back.
    const bool isDistributed = parts.size() == selections_.size();
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    for (std::size_t index = 0; index < selections_.size(); ++index) {
        const ByteRange range = selections_[index].range();
        const Rope part = isDistributed ? Rope::fromText(parts[index]) : inserted;
        const ByteOffset caret = range.start + shift + part.byteCount();
        selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
        edits.push_back({.range = range, .text = part});
        shift += part.byteCount() - range.length();
    }
    const bool isTyping = !contains(text, '\n') && text.size() <= 16;
    applyEdits(edits, std::move(selections), isTyping ? Document::EditKind::Typing : Document::EditKind::Other);
}

void DocumentView::replaceTyped(ByteRange range, const std::string& text) {
    document_->commitMarkedText();
    const ByteRange primary = selections_[static_cast<std::size_t>(primary_)].range();
    const std::string replaced = rope().string(range);
    const auto counterpart = [&](const Selection& selection) {
        return ByteRange{.start = selection.range().start + (range.start - primary.start),
                         .end = selection.range().end + (range.end - primary.end)};
    };
    const bool isEverywhere = std::ranges::all_of(selections_, [&](const Selection& selection) {
        const ByteRange other = counterpart(selection);
        return other.start >= ByteOffset{0} && other.start <= other.end && other.end <= rope().endOffset() &&
               rope().string(other) == replaced;
    });
    const Rope inserted = Rope::fromText(text);
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    for (const Selection& selection : isEverywhere ? selections_ : std::vector<Selection>{Selection{}}) {
        const ByteRange own = isEverywhere ? counterpart(selection) : range;
        const ByteOffset caret = own.start + shift + inserted.byteCount();
        selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
        edits.push_back({.range = own, .text = inserted});
        shift += inserted.byteCount() - own.length();
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Typing);
}

void DocumentView::replace(ByteRange range, const std::string& text) {
    document_->commitMarkedText();
    selections_ = {{.anchor = range.start, .head = range.end, .goalX = {}}};
    primary_ = 0;
    insertAs(Rope::fromText(text), Document::EditKind::Other);
}

void DocumentView::insertAs(const Rope& text, Document::EditKind kind) {
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const ByteOffset caret = range.start + shift + text.byteCount();
        selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
        edits.push_back({.range = range, .text = text});
        shift += text.byteCount() - range.length();
    }
    applyEdits(edits, std::move(selections), kind);
}

void DocumentView::removeInDirection(Motion motion) {
    document_->endComposing(*this);
    std::vector<Edit> edits;
    ByteOffset previousEnd{0};
    for (const Selection& selection : selections_) {
        ByteRange range = selection.range();
        if (range.isEmpty()) {
            const ByteOffset target = moved(selection, motion);
            range = {.start = std::min(target, selection.head), .end = std::max(target, selection.head)};
        }
        range.start = std::max(range.start, previousEnd);
        range.end = std::max(range.end, range.start);
        previousEnd = range.end;
        edits.push_back({.range = range, .text = {}});
    }
    removeRanges(edits);
}

void DocumentView::removeRanges(const std::vector<Edit>& edits) {
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    for (const Edit& edit : edits) {
        const ByteOffset caret = edit.range.start + shift;
        selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
        shift -= edit.range.length();
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Deleting);
}

bool DocumentView::copiesWholeLines() const {
    return std::ranges::all_of(selections_, [](const Selection& selection) { return selection.range().isEmpty(); });
}

std::string DocumentView::copiedText() const {
    if (!copiesWholeLines()) {
        return selectedText();
    }
    std::string text;
    for (const LineBlock& block : lineBlocks()) {
        for (LineIndex line = block.first; line <= block.last; line = line + 1) {
            text += rope().string({.start = document_->startOf(line), .end = document_->visibleEnd(line)});
            text += Document::lineBreak(document_->lineEnding());
        }
    }
    return text;
}

void DocumentView::cut() {
    if (copiesWholeLines()) {
        removeLines();
        return;
    }
    document_->endComposing(*this);
    insertAs({}, Document::EditKind::Other);
}

void DocumentView::paste(const std::string& text, bool isWholeLines) {
    document_->endComposing(*this);
    const std::string converted = Document::withLineEndings(text, document_->lineEnding());
    if (isWholeLines && copiesWholeLines()) {
        pasteLines(converted);
        return;
    }
    // Several cursors may each have their own part to take, which isn't one piece of code.
    insertText(selections_.size() == 1 ? indentedForPasting(converted, selections_.front()) : converted);
}

void DocumentView::pasteAsIs(const std::string& text) {
    insertText(Document::withLineEndings(text, document_->lineEnding()));
}

void DocumentView::pasteLines(const std::string& text) {
    const std::string lines = text.ends_with('\n') ? text : text + newline().string();
    std::vector<Edit> edits;
    for (const Selection& selection : selections_) {
        const ByteOffset start = rope().lineStart(rope().line(selection.head));
        if (edits.empty() || edits.back().range.start != start) {
            edits.push_back({.range = {.start = start, .end = start},
                             .text = Rope::fromText(atLevelOf(lines, rope().line(start)))});
        }
    }
    // After what was pasted, so pasting again goes below it.
    std::vector<Selection> selections;
    for (const Edit& edit : edits) {
        const ByteOffset caret = moved(edits, edit.range.start, true);
        selections.push_back({.anchor = caret, .head = caret, .goalX = {}});
    }
    applyEdits(edits, std::move(selections), Document::EditKind::Other);
}

void DocumentView::setMarkedText(const std::string& text, std::int64_t selectedStart, std::int64_t selectedEnd) {
    document_->endComposing(*this);
    const ByteRange range = selections_[static_cast<std::size_t>(primary_)].range();
    Marked marked{.range = {.start = range.start, .end = range.start + static_cast<std::int64_t>(text.size())},
                  .replaced = rope().slice(range),
                  .selectionsBefore = selections_,
                  .primaryBefore = primary_};
    const Rope composed = Rope::fromText(text);
    document_->edit(range, composed, this);
    selections_ = {{.anchor = range.start + composed.byte({selectedStart}).value,
                    .head = range.start + composed.byte({selectedEnd}).value,
                    .goalX = {}}};
    primary_ = 0;
    marked_ = std::move(marked);
    document_->composing_ = this;
    document_->settleViews();
}

void DocumentView::cancelMarkedText() {
    if (!marked_) {
        return;
    }
    const Marked marked = std::move(*marked_);
    marked_.reset();
    document_->composing_ = nullptr;
    document_->edit(marked.range, marked.replaced, this);
    takeSelections(marked.selectionsBefore);
    primary_ = marked.primaryBefore;
    document_->settleViews();
}

void DocumentView::commitMarkedText() {
    if (marked_) {
        const std::string text = rope().string(marked_->range);
        cancelMarkedText();
        insertText(text);
    }
}

} // namespace transom
