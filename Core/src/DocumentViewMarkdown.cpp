#include "TransomCore/DocumentView.h"

#include "Editing/MarkdownBlockFormat.h"
#include "Editing/MarkdownBlocks.h"
#include "Editing/MarkdownCode.h"
#include "Editing/MarkdownQuotes.h"
#include "Editing/MarkdownShapes.h"
#include "Editing/MarkdownSpans.h"
#include "Editing/MarkdownTables.h"
#include "Markdown/Tree.h"
#include "Markdown/TypingPlace.h"
#include "TransomCore/Characters.h"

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

// Swift reads the header, and can't have an optional of a type it doesn't know there.
const FormattedMarkdown* whenThere(const std::optional<FormattedMarkdown>& formatted) {
    return formatted ? &*formatted : nullptr;
}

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
    // A mark between a `\` and a `|` would make another cell.
    if (found && format <= MarkdownFormat::Link && text.find('|') != std::string::npos &&
        !keepsCells(text, primarySelection().head, found->changes)) {
        return false;
    }
    return apply(whenThere(found), Document::EditKind::Other);
}

bool DocumentView::apply(const FormattedMarkdown* formatted, Document::EditKind kind) {
    if (formatted == nullptr) {
        return false;
    }
    std::vector<Edit> edits;
    edits.reserve(formatted->changes.size());
    for (const TextChange& change : formatted->changes) {
        edits.push_back({.range = change.range, .text = Rope::fromText(change.text)});
    }
    applyEdits(edits, formatted->selections, kind);
    return true;
}

MarkdownTables DocumentView::markdownTables(const std::string& text) const {
    return {text, document_->indentation().usesTabs, Document::lineBreak(document_->lineEnding())};
}

MarkdownCode DocumentView::markdownCode(const std::string& text) const {
    return {text, document_->indentation().usesTabs, Document::lineBreak(document_->lineEnding())};
}

// MARK: Typing

// Whether some text can't change anything but what's around the cursor, going only by its line.
bool DocumentView::isPlainInPreview(const std::string& text, PreviewPlace place) const {
    const ByteRange range = primaryRange();
    if (!range.isEmpty() || text.find_first_of("|\\\r\n`~") != std::string::npos) {
        return false;
    }
    const LineIndex index = rope().line(range.start);
    const ByteOffset start = rope().lineStart(index);
    const std::string line = rope().string({.start = start, .end = document_->visibleEnd(index)});
    const auto cursor = static_cast<std::size_t>(range.start - start);
    const std::size_t first = std::min(line.find_first_not_of(" \t>"), line.size());
    if (place == PreviewPlace::Code) {
        return cursor > first && line.find("``") == std::string::npos && line.find("~~") == std::string::npos;
    }
    const std::size_t last = line.find_last_not_of(kSpaces);
    return first < cursor && cursor <= last && line[first] == '|' && line[last] == '|' && line[last - 1] != '\\' &&
           line[cursor - 1] != '\\';
}

bool DocumentView::replaceInPreview(const std::string& text, PreviewPlace place, Document::EditKind kind) {
    document_->endComposing(*this);
    keepOnlyPrimary();
    const std::string file = rope().string();
    const ByteRange range = primaryRange();
    if (place == PreviewPlace::Cell) {
        const MarkdownTables tables = markdownTables(file);
        if (tables.hasCellAt(range.start) && apply(whenThere(tables.replaced(range, text)), kind)) {
            return true;
        }
        if (tables.hasCellAt(range.start) && range.isEmpty()) {
            return false;
        }
    } else if (place == PreviewPlace::Code) {
        const MarkdownCode code = markdownCode(file);
        if (code.hasFencesAt(range.start) && apply(whenThere(code.replaced(range, text)), kind)) {
            return true;
        }
        if (code.hasFencesAt(range.start) && range.isEmpty()) {
            return false;
        }
    }
    const ByteRange whole = withWholeShapes(file, range);
    const std::string added = Document::withLineEndings(text, document_->lineEnding());
    if (!range.isEmpty() && !keepsShapes(file, {{.range = whole, .text = added}})) {
        return false;
    }
    const std::vector<Edit> edits{{.range = whole, .text = Rope::fromText(added)}};
    const ByteOffset cursor = whole.start + static_cast<std::int64_t>(added.size());
    applyEdits(edits, {Selection{.anchor = cursor, .head = cursor, .goalX = {}}}, kind);
    return true;
}

void DocumentView::curlTypedQuotes() {
    if (document_->language() != Language::withId("markdown") || rope().byteCount() > kLongestToFormat ||
        rope().isMissingIn({.start = {0}, .end = rope().endOffset()})) {
        return;
    }
    const auto isQuote = [&](ByteOffset place) {
        const std::string found = rope().string({.start = place, .end = place + 1});
        return found == "\"" || found == "'";
    };
    std::vector<ByteOffset> places;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        if (range.start.value > 0 && isQuote(range.start + -1)) {
            places.push_back(range.start + -1);
        }
        // One of a pair goes on each side of what was selected.
        if (!range.isEmpty() && isQuote(range.end)) {
            places.push_back(range.end);
        }
    }
    if (places.empty()) {
        return;
    }
    const std::string text = rope().string();
    std::vector<Edit> edits;
    for (const ByteOffset place : places) {
        // Reading the text inside a block changes what was read.
        const std::string_view curled = MarkdownQuotes(text).curled(place);
        if (!curled.empty()) {
            edits.push_back({.range = {.start = place, .end = place + 1}, .text = Rope::fromText(std::string(curled))});
        }
    }
    if (!edits.empty()) {
        applyEdits(edits, Document::EditKind::Other);
    }
}

bool DocumentView::typeInPreview(const std::string& text, PreviewPlace place) {
    if (place == PreviewPlace::Text && primaryRange().isEmpty()) {
        typeInParagraph(text);
        return true;
    }
    if (place != PreviewPlace::Text && isPlainInPreview(text, place)) {
        typeText(text);
        return true;
    }
    const ByteRange range = primaryRange();
    if (place == PreviewPlace::Text && !range.isEmpty() && text.size() == 1 &&
        rope().string(range).find('\n') == std::string::npos) {
        // One of a pair goes around what's selected.
        typeText(text);
        return true;
    }
    return replaceInPreview(text, place, text.size() == 1 ? Document::EditKind::Typing : Document::EditKind::Other);
}

void DocumentView::typeInParagraph(const std::string& text) {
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
    if (isAtEnd && (text == "`" || text == "~") && before.ends_with(text + text) &&
        before.find_last_not_of(text.front()) + 3 >= before.size()) {
        const std::string ending =
            MarkdownCode::ending(rope().string(), place, text, Document::lineBreak(document_->lineEnding()));
        if (!ending.empty()) {
            const ByteOffset cursor = place + 1;
            applyEdits({{.range = {.start = place, .end = place}, .text = Rope::fromText(text + ending)}},
                       {Selection{.anchor = cursor, .head = cursor, .goalX = {}}}, Document::EditKind::Other);
            return;
        }
    }
    typeText(text);
}

// MARK: Backspace and Tab

bool DocumentView::removeInPreview(PreviewPlace place) {
    if (!primaryRange().isEmpty()) {
        return replaceInPreview("", place, Document::EditKind::Deleting);
    }
    document_->endComposing(*this);
    keepOnlyPrimary();
    const ByteOffset cursor = primaryRange().start;
    const ByteOffset previous = previousCharacterBoundary(rope(), cursor);
    const std::string removed = rope().string({.start = previous, .end = cursor});
    const bool isAfterEscape = previous.value > 0 && rope().string({.start = previous + -1, .end = previous}) == "\\";
    const bool isPlainInCell = isPlainInPreview(removed, place) && removed != " " && !isAfterEscape;
    if (place == PreviewPlace::Cell && !isPlainInCell) {
        const std::string file = rope().string();
        const MarkdownTables tables = markdownTables(file);
        if (tables.hasCellAt(cursor)) {
            return apply(whenThere(tables.removedBackward(cursor, previous)), Document::EditKind::Deleting);
        }
    } else if (place == PreviewPlace::Code && (!isPlainInPreview(removed, place) || removed == " ")) {
        const std::string file = rope().string();
        const MarkdownCode code = markdownCode(file);
        if (code.hasFencesAt(cursor)) {
            bool isPlain = false;
            auto found = code.removedBackward(cursor, document_->indentation().columns, isPlain);
            return apply(whenThere(isPlain ? code.replaced({.start = previous, .end = cursor}, "") : found),
                         Document::EditKind::Deleting);
        }
    }
    if (place == PreviewPlace::Code &&
        cursor == rope().lineStart(rope().line(cursor)) + static_cast<std::int64_t>(markdownPrefix(cursor).size())) {
        // Code without fences, whose lines the app joins as it does paragraphs.
        return false;
    }
    removeBackward();
    return true;
}

void DocumentView::joinInPreview(ByteRange between) {
    document_->endComposing(*this);
    const std::string file = rope().string();
    const std::string text = rope().string(between);
    const std::size_t blank = text.find_last_not_of(" \t\r\n>") + 1;
    const ByteRange blankRange{.start = between.start + static_cast<std::int64_t>(blank), .end = between.end};
    const bool isBelowShape = endsShape(file, blankRange.start);
    const bool isEmptyLine = between.end == document_->visibleEnd(rope().line(between.end));
    if (blank > 0 && !isBelowShape) {
        // Something that doesn't show, such as where a link goes.
        setSelection(between.end, between.end);
        removeBackward();
    } else if ((!isBelowShape || isEmptyLine) && keepsShapes(file, {{.range = blankRange, .text = {}}})) {
        replace(blankRange, "");
    } else {
        setSelection(between.start, between.start);
    }
}

bool DocumentView::goToCell(bool isBackward) {
    document_->endComposing(*this);
    const std::string file = rope().string();
    return apply(whenThere(markdownTables(file).stepped(primarySelection().head,
                                                        isBackward ? CellStep::Previous : CellStep::Next)),
                 Document::EditKind::Other);
}

bool DocumentView::indentCode(bool isOut) {
    document_->endComposing(*this);
    keepOnlyPrimary();
    const std::string file = rope().string();
    const MarkdownCode code = markdownCode(file);
    if (code.hasFencesAt(primaryRange().start)) {
        return apply(whenThere(code.indented(primaryRange(), isOut, document_->indentation().columns)),
                     Document::EditKind::Other);
    }
    if (isOut) {
        outdentLines();
    } else {
        insertIndent();
    }
    return true;
}

bool DocumentView::goBelowCode() {
    const std::string file = rope().string();
    return primaryRange().isEmpty() &&
           apply(whenThere(markdownCode(file).below(primarySelection().head)), Document::EditKind::Other);
}

// MARK: Return

// What an image is written with is one thing, so Return in it goes on after it.
void DocumentView::leaveImage() {
    const ByteRange range = primaryRange();
    const LineIndex line = rope().line(range.start);
    const std::string written = rope().string({.start = rope().lineStart(line), .end = rope().lineEnd(line)});
    if (written.find("![") == std::string::npos) {
        return;
    }
    const markdown::Tree tree = markdown::readMarkdown(rope().string());
    const auto leave = [&](markdown::NodeId from) {
        tree.walk(from, [&](markdown::NodeId id, bool isEntering) {
            const markdown::Node& node = tree[id];
            if (isEntering && node.kind == markdown::NodeKind::Image && node.source.start < range.start &&
                range.end < node.source.end) {
                setSelection(node.source.end, node.source.end);
            }
        });
    };
    leave(markdown::Tree::kRoot);
    for (const auto& [label, footnote] : tree.footnotes) {
        leave(footnote);
    }
}

bool DocumentView::startsTable(ByteOffset place) const {
    const LineIndex index = rope().line(place);
    const std::string line = rope().string({.start = rope().lineStart(index), .end = document_->visibleEnd(index)});
    return primaryRange().isEmpty() && place == document_->visibleEnd(index) && line.ends_with('|') &&
           line.find('|') + 1 < line.size();
}

bool DocumentView::insertParagraph(PreviewPlace place) {
    document_->endComposing(*this);
    keepOnlyPrimary();
    if (place != PreviewPlace::Text || startsTable(primaryRange().start)) {
        const std::string file = rope().string();
        const ByteOffset cursor = primaryRange().start;
        if (place == PreviewPlace::Code) {
            const MarkdownCode code = markdownCode(file);
            if (code.hasFencesAt(cursor)) {
                return apply(whenThere(code.nextLine(primaryRange())), Document::EditKind::Other);
            }
            insertNewline();
            return true;
        }
        const MarkdownTables tables = markdownTables(file);
        const auto below = [&] {
            auto found = tables.stepped(cursor, CellStep::Below);
            return found ? std::move(found) : tables.leaving(cursor);
        };
        if (place == PreviewPlace::Cell) {
            return apply(whenThere(tables.leavingAbove(cursor)), Document::EditKind::Other) ||
                   apply(whenThere(below()), Document::EditKind::Other);
        }
        if (apply(whenThere(tables.started(cursor)), Document::EditKind::Other)) {
            return true;
        }
    }
    if (!primaryRange().isEmpty() &&
        !keepsShapes(rope().string(), {{.range = primaryRange(), .text = std::string("\n\n")}})) {
        return false;
    }
    leaveImage();
    const ByteRange range = primaryRange();
    if (changeMarkdown([&](const MarkdownBlocks& blocks) { return blocks.nextLine(range); })) {
        const ByteOffset end = primaryRange().end;
        setSelection(end, end);
        return true;
    }
    const std::string ending(Document::lineBreak(document_->lineEnding()));
    const std::string prefix = markdownPrefix(range.start);
    const ByteOffset start = rope().lineStart(rope().line(range.start));
    const bool isAtStart = range.start == start + static_cast<std::int64_t>(prefix.size());
    // Without a space at the end of the line in between.
    const std::string between = prefix.substr(0, prefix.find_last_not_of(kSpaces) + 1);
    const bool isEmptyLine = isAtStart && document_->visibleEnd(rope().line(range.start)) == range.start;
    insertText(isEmptyLine ? ending + prefix : ending + between + ending + prefix);
    return true;
}

bool DocumentView::insertLineBreak(PreviewPlace place) {
    if (place == PreviewPlace::Cell) {
        return replaceInPreview("<br>", place, Document::EditKind::Other);
    }
    if (place == PreviewPlace::Code) {
        return insertParagraph(place);
    }
    if (!primaryRange().isEmpty() &&
        !keepsShapes(rope().string(), {{.range = primaryRange(), .text = std::string("\n")}})) {
        return false;
    }
    leaveImage();
    const SelectionSpan selection = primarySelection();
    const ByteOffset cursor = std::min(selection.anchor, selection.head);
    const std::string prefix = markdownPrefix(cursor);
    const ByteOffset start = rope().lineStart(rope().line(cursor)) + static_cast<std::int64_t>(prefix.size());
    // A heading is one line, and there's nothing to break in an empty one.
    if (start == cursor || rope().string({.start = start, .end = start + 1}) == "#") {
        return insertParagraph(place);
    }
    insertText("\\" + std::string(Document::lineBreak(document_->lineEnding())) + prefix);
    return true;
}

} // namespace transom
