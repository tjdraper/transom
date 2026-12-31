#include "TransomCore/DocumentView.h"

#include "Editing/MarkdownBlockFormat.h"
#include "Editing/MarkdownBlocks.h"
#include "Editing/MarkdownSpans.h"
#include "Markdown/TypingPlace.h"

#include <algorithm>
#include <cstddef>
#include <functional>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

// The commands that go by what a Markdown file says, and what a key does in its preview, where that isn't what it does
// in the code.

namespace transom {

namespace {

constexpr std::string_view kSpaces = " \t";

// Reading a longer one takes long enough to notice.
constexpr std::int64_t kLongestToFormat = 8'000'000;

} // namespace

// What a line starts with before its own text, such as `  > `.
std::string DocumentView::markdownPrefix(ByteOffset place) const {
    const ByteOffset start = rope().lineStart(rope().line(place));
    const std::string before = rope().string({.start = start, .end = place});
    return before.substr(0, std::min(before.find_first_not_of(" \t>"), before.size()));
}

// Makes changes to the lists and quotes around the main cursor, which stays with its text. False when there are none.
bool DocumentView::changeMarkdown(const std::function<std::vector<TextChange>(const MarkdownBlocks&)>& change) {
    document_->endComposing(*this);
    const std::string text = rope().string();
    const auto place = markdown::TypingPlace::of(text, primarySelection().head);
    const MarkdownBlocks blocks(place ? place->text() : text, document_->indentation().usesTabs,
                                Document::lineBreak(document_->lineEnding()));
    std::vector<Edit> edits;
    for (const TextChange& each : change(blocks)) {
        edits.push_back({.range = place ? place->original(each.range) : each.range, .text = Rope::fromText(each.text)});
    }
    if (edits.empty()) {
        return false;
    }
    applyEdits(edits, Document::EditKind::Other);
    return true;
}

ByteRange DocumentView::primaryRange() const {
    const SelectionSpan span = primarySelection();
    return {.start = std::min(span.anchor, span.head), .end = std::max(span.anchor, span.head)};
}

bool DocumentView::indentItems() {
    return changeMarkdown([&](const MarkdownBlocks& blocks) { return blocks.indented(primaryRange()); });
}

bool DocumentView::outdentItems() {
    return changeMarkdown([&](const MarkdownBlocks& blocks) { return blocks.outdented(primaryRange()); });
}

bool DocumentView::removeBlockMark(ByteOffset textStart) {
    setSelection(textStart, textStart);
    return changeMarkdown([&](const MarkdownBlocks& blocks) { return blocks.withoutMark(textStart); });
}

bool DocumentView::toggleTask(ByteOffset box) {
    const std::string found = rope().string({.start = box, .end = box + 3});
    if (found != "[ ]" && found != "[x]" && found != "[X]") {
        return false;
    }
    document_->endComposing(*this);
    const std::vector<Edit> edits{
        {.range = {.start = box + 1, .end = box + 2}, .text = Rope::fromText(found == "[ ]" ? "x" : " ")}};
    applyEdits(edits, Document::EditKind::Other);
    return true;
}

bool DocumentView::formatMarkdown(MarkdownFormat format) {
    document_->endComposing(*this);
    if (rope().byteCount() > kLongestToFormat || rope().isMissingIn({.start = {0}, .end = rope().endOffset()})) {
        return false;
    }
    const std::string text = rope().string();
    const auto find = [&]() -> std::optional<FormattedMarkdown> {
        const auto toggled = [&](markdown::NodeKind kind) { return MarkdownSpans(text, selections_).toggled(kind); };
        switch (format) {
        case MarkdownFormat::Bold:
            return toggled(markdown::NodeKind::Strong);
        case MarkdownFormat::Italic:
            return toggled(markdown::NodeKind::Emphasis);
        case MarkdownFormat::Strikethrough:
            return toggled(markdown::NodeKind::Strikethrough);
        case MarkdownFormat::Code:
            return toggled(markdown::NodeKind::CodeSpan);
        case MarkdownFormat::Link:
            return MarkdownSpans(text, selections_).linked();
        default:
            return MarkdownBlockFormat::formatted(text, selections_, format, document_->indentation().usesTabs,
                                                  Document::lineBreak(document_->lineEnding()));
        }
    };
    std::optional<FormattedMarkdown> found = find();
    if (!found) {
        return false;
    }
    std::vector<Edit> edits;
    for (const TextChange& change : found->changes) {
        edits.push_back({.range = change.range, .text = Rope::fromText(change.text)});
    }
    applyEdits(edits, std::move(found->selections), Document::EditKind::Other);
    return true;
}

void DocumentView::typeInPreview(const std::string& text) {
    const ByteOffset place = primarySelection().head;
    const LineIndex line = rope().line(place);
    const std::string before = rope().string({.start = rope().lineStart(line), .end = place});
    const std::string after = rope().string({.start = place, .end = document_->visibleEnd(line)});
    const bool isAtEnd = after.find_first_not_of(kSpaces) == std::string::npos;
    const auto isAfter = [&](std::string_view ending) {
        return before.ends_with(ending) &&
               markdown::endsWithMarker(std::string_view(before).substr(0, before.size() - ending.size()));
    };
    if (selectionCount() > 1 || !primaryRange().isEmpty()) {
        typeText(text);
        return;
    }
    const bool isMark = text == " " || text == "x" || text == "X";
    const bool isClosing = text == "]" && (isAfter("[ ") || isAfter("[x") || isAfter("[X"));
    if ((isMark && isAfter("[") && after.starts_with(']')) || isClosing) {
        const std::string box = isClosing ? "] " : text + "] ";
        const std::size_t bracket = after.starts_with(']') ? 1 : 0;
        const std::size_t replaced = bracket + (after.substr(bracket).starts_with(' ') ? 1 : 0);
        replace({.start = place, .end = place + static_cast<std::int64_t>(replaced)}, box);
        return;
    }
    if (isAtEnd && (isAfter("[ ] ") || isAfter("[x] ") || isAfter("[X] ")) && (text == "]" || text == " ")) {
        return;
    }
    const bool isRightAfterBox = isAtEnd && (isAfter("[ ]") || isAfter("[x]") || isAfter("[X]"));
    if (isRightAfterBox && text != " ") {
        insertText(" " + text);
        return;
    }
    typeText(text);
}

void DocumentView::insertParagraph() {
    document_->endComposing(*this);
    keepOnlyPrimary();
    const ByteRange range = primaryRange();
    if (changeMarkdown([&](const MarkdownBlocks& blocks) { return blocks.nextLine(range); })) {
        const ByteOffset end = primaryRange().end;
        setSelection(end, end);
        return;
    }
    const std::string ending(Document::lineBreak(document_->lineEnding()));
    const std::string prefix = markdownPrefix(range.start);
    const ByteOffset start = rope().lineStart(rope().line(range.start));
    const bool isAtStart = range.start == start + static_cast<std::int64_t>(prefix.size());
    // Without a space at the end of the line in between.
    const std::string between = prefix.substr(0, prefix.find_last_not_of(kSpaces) + 1);
    const bool isEmptyLine = isAtStart && document_->visibleEnd(rope().line(range.start)) == range.start;
    insertText(isEmptyLine ? ending + prefix : ending + between + ending + prefix);
}

void DocumentView::insertLineBreak() {
    const SelectionSpan selection = primarySelection();
    const ByteOffset place = std::min(selection.anchor, selection.head);
    const std::string prefix = markdownPrefix(place);
    const ByteOffset start = rope().lineStart(rope().line(place)) + static_cast<std::int64_t>(prefix.size());
    // A heading is one line, and there's nothing to break in an empty one.
    if (start == place || rope().string({.start = start, .end = start + 1}) == "#") {
        insertParagraph();
        return;
    }
    insertText("\\" + std::string(Document::lineBreak(document_->lineEnding())) + prefix);
}

} // namespace transom
