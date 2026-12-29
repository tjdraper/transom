#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <string_view>
#include <utility>

namespace transom {

namespace {

bool contains(std::string_view text, char character) {
    return text.find(character) != std::string_view::npos;
}

} // namespace

void DocumentView::applyTransaction(const std::vector<std::pair<ByteRange, Rope>>& replacements,
                                    Document::EditKind kind) {
    Document::Transaction transaction{
        .changes = {}, .selectionsBefore = selections_, .selectionsAfter = {}, .kind = kind, .keepsLines = false};
    std::vector<Selection> updated;
    std::int64_t shift = 0;
    for (const auto& [range, inserted] : replacements) {
        const ByteRange current{.start = range.start + shift, .end = range.end + shift};
        if (!current.isEmpty() || inserted.byteCount() > 0) {
            transaction.changes.push_back(
                {.start = current.start, .removed = rope().slice(current), .inserted = inserted});
            document_->edit(current, inserted, this);
        }
        const ByteOffset caret = current.start + inserted.byteCount();
        updated.push_back({.anchor = caret, .head = caret, .goalX = {}});
        shift += inserted.byteCount() - range.length();
    }
    selections_ = std::move(updated);
    primary_ = std::min(primary_, selectionCount() - 1);
    normalizeSelections();
    transaction.selectionsAfter = selections_;
    document_->settleViews();
    if (!transaction.changes.empty()) {
        document_->record(std::move(transaction));
    }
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
    std::vector<std::pair<ByteRange, Rope>> replacements;
    replacements.reserve(selections_.size());
    for (std::size_t index = 0; index < selections_.size(); ++index) {
        replacements.emplace_back(selections_[index].range(), isDistributed ? Rope::fromText(parts[index]) : inserted);
    }
    const bool isTyping = !contains(text, '\n') && text.size() <= 16;
    applyTransaction(replacements, isTyping ? Document::EditKind::Typing : Document::EditKind::Other);
}

void DocumentView::paste(const std::string& text) {
    insertText(Document::withLineEndings(text, document_->lineEnding()));
}

void DocumentView::insertNewline() {
    document_->endComposing(*this);
    std::vector<std::pair<ByteRange, Rope>> replacements;
    replacements.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const ByteOffset lineStart = rope().lineStart(rope().line(range.start));
        ByteOffset indentEnd = lineStart;
        while (indentEnd < range.start && classify(characterAt(rope(), indentEnd).character) == CharacterClass::Space) {
            indentEnd = nextCharacterBoundary(rope(), indentEnd);
        }
        replacements.emplace_back(range, Rope::fromText(std::string(Document::lineBreak(document_->lineEnding())) +
                                                        rope().string({.start = lineStart, .end = indentEnd})));
    }
    applyTransaction(replacements, Document::EditKind::Other);
}

void DocumentView::insertIndent() {
    document_->endComposing(*this);
    const Indentation indentation = document_->indentation();
    std::vector<std::pair<ByteRange, Rope>> replacements;
    replacements.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        std::string indent = "\t";
        if (!indentation.usesTabs) {
            const LayoutMetrics columns{
                .cellWidth = 1, .wideWidth = 2, .tabColumns = metrics_.tabColumns, .wrapWidth = 0};
            const ByteOffset lineStart = rope().lineStart(rope().line(range.start));
            const auto column =
                static_cast<int>(measureWidth(rope(), {.start = lineStart, .end = range.start}, 0, columns));
            indent = std::string(static_cast<std::size_t>(indentation.columns - (column % indentation.columns)), ' ');
        }
        replacements.emplace_back(range, Rope::fromText(indent));
    }
    applyTransaction(replacements, Document::EditKind::Other);
}

void DocumentView::replace(ByteRange range, const std::string& text) {
    document_->commitMarkedText();
    selections_ = {{.anchor = range.start, .head = range.end, .goalX = {}}};
    primary_ = 0;
    applyTransaction({{range, Rope::fromText(text)}}, Document::EditKind::Other);
}

void DocumentView::removeInDirection(Motion motion) {
    document_->endComposing(*this);
    std::vector<std::pair<ByteRange, Rope>> replacements;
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
        replacements.emplace_back(range, Rope{});
    }
    applyTransaction(replacements, Document::EditKind::Deleting);
}

void DocumentView::setMarkedText(const std::string& text, std::int64_t selectedStart, std::int64_t selectedEnd) {
    document_->endComposing(*this);
    const ByteRange range = selections_[static_cast<std::size_t>(primary_)].range();
    Marked marked{.range = {.start = range.start, .end = range.start + static_cast<std::int64_t>(text.size())},
                  .replaced = rope().slice(range),
                  .selectionsBefore = selections_};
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
