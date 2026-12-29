#include "TransomCore/Document.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <array>
#include <cstdlib>
#include <cstring>
#include <iterator>
#include <ranges>
#include <string_view>
#include <utility>

namespace transom {

namespace {

bool contains(std::string_view text, char character) {
    return text.find(character) != std::string_view::npos;
}

std::string_view lineBreak(LineEnding ending) {
    return ending == LineEnding::CrLf ? "\r\n" : "\n";
}

std::string withLineEndings(std::string_view text, LineEnding ending) {
    std::string result;
    result.reserve(text.size());
    for (std::size_t index = 0; index < text.size(); ++index) {
        const bool isPair = text[index] == '\r' && index + 1 < text.size() && text[index + 1] == '\n';
        if (isPair) {
            ++index;
        }
        if (text[index] == '\n' || text[index] == '\r') {
            result += lineBreak(ending);
        } else {
            result.push_back(text[index]);
        }
    }
    return result;
}

} // namespace

Document* Document::create() {
    return new Document();
}

void Document::setText(std::string text) {
    text_ = Rope::fromText(std::move(text));
    std::vector<LineInfo> lines;
    lines.reserve(static_cast<std::size_t>(text_.lineCount()));
    std::int64_t length = 0;
    for (ByteOffset offset{0}; offset < text_.endOffset();) {
        const std::string_view chunk = text_.chunk(offset).text;
        const char* cursor = chunk.data();
        const char* limit = cursor + chunk.size();
        while (const void* newline = std::memchr(cursor, '\n', static_cast<std::size_t>(limit - cursor))) {
            const char* found = static_cast<const char*>(newline);
            length += found - cursor;
            lines.push_back({.length = static_cast<std::uint32_t>(length),
                             .rows = estimatedRows(static_cast<std::uint32_t>(length))});
            length = 0;
            cursor = found + 1;
        }
        length += limit - cursor;
        offset = offset + static_cast<std::int64_t>(chunk.size());
    }
    lines.push_back(
        {.length = static_cast<std::uint32_t>(length), .rows = estimatedRows(static_cast<std::uint32_t>(length))});
    lines_.reset(std::move(lines));

    longLines_.clear();
    fragments_.clear();
    anchor_ = {};
    selections_ = {Selection{}};
    primary_ = 0;
    undo_.clear();
    redo_.clear();
    marked_.reset();
    pendingChanges_.clear();
    arriving_.clear();
}

void Document::append(const std::string& text) {
    applyChange({.start = text_.endOffset(), .end = text_.endOffset()}, Rope::fromText(text));
}

void Document::readFormat() {
    constexpr std::int64_t kLinesRead = 5000;
    constexpr std::int64_t kLongestIndent = 256;
    std::int64_t windowsEndings = 0;
    std::int64_t tabbed = 0;
    std::int64_t previous = 0;
    std::array<std::int64_t, 9> steps{};
    const std::int64_t lines = std::min(lines_.lineCount(), kLinesRead);
    for (std::int64_t index = 0; index < lines; ++index) {
        const ByteRange line = lineRange({index});
        const bool isEnded = index + 1 < lines_.lineCount();
        if (isEnded && !line.isEmpty() && characterBefore(text_, line.end).character == '\r') {
            ++windowsEndings;
        }
        const std::string start =
            text_.string({.start = line.start, .end = std::min(line.end, line.start + kLongestIndent)});
        const std::size_t indent = start.find_first_not_of(' ');
        if (start.starts_with('\t')) {
            ++tabbed;
        } else if (indent != std::string::npos && start[indent] != '\r') {
            const auto step = static_cast<std::size_t>(std::abs(static_cast<std::int64_t>(indent) - previous));
            // A single space is usually a comment's own alignment.
            if (step >= 2 && step < steps.size()) {
                ++steps.at(step);
            }
            previous = static_cast<std::int64_t>(indent);
        }
    }
    lineEnding_ = windowsEndings * 2 > std::min(lines, lines_.lineCount() - 1) ? LineEnding::CrLf : LineEnding::Lf;
    const auto* const commonest = std::ranges::max_element(steps);
    if (tabbed > *commonest) {
        indentation_ = {.usesTabs = true, .columns = kDefaultColumns};
    } else if (*commonest > 0) {
        indentation_ = {.usesTabs = false, .columns = static_cast<int>(std::distance(steps.cbegin(), commonest))};
    } else {
        indentation_ = {};
    }
}

void Document::convertLineEndings(LineEnding ending) {
    commitMarkedText();
    struct Place {
        LineIndex line;
        std::int64_t byte = 0;
    };
    const auto placeOf = [&](ByteOffset offset) {
        const LineIndex line = text_.line(offset);
        return Place{.line = line, .byte = offset - text_.lineStart(line)};
    };
    std::vector<std::pair<Place, Place>> places;
    places.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        places.emplace_back(placeOf(selection.anchor), placeOf(selection.head));
    }
    const std::string before = text_.string();
    const std::string after = withLineEndings(before, ending);
    lineEnding_ = ending;
    if (after == before) {
        return;
    }
    applyTransaction({{{.start = {0}, .end = text_.endOffset()}, Rope::fromText(after)}}, EditKind::Other);
    const auto offsetOf = [&](const Place& place) {
        const ByteOffset start = text_.lineStart(place.line);
        return std::min(start + place.byte, visibleEnd(place.line));
    };
    selections_.clear();
    for (const auto& [anchor, head] : places) {
        selections_.push_back({.anchor = offsetOf(anchor), .head = offsetOf(head), .goalX = {}});
    }
    normalizeSelections();
    undo_.back().selectionsAfter = selections_;
}

ByteOffset Document::visibleEnd(LineIndex line) const {
    const ByteRange range = lineRange(line);
    const bool isReturn = !range.isEmpty() && characterBefore(text_, range.end).character == '\r';
    return isReturn ? range.end - 1 : range.end;
}

void Document::applyChange(ByteRange removed, const Rope& inserted) {
    const Rope before = text_;
    const LineIndex line = before.line(removed.start);
    const std::int64_t removedNewlines = before.line(removed.end).value - line.value;
    const LineEdit edit{
        .start = removed.start - before.lineStart(line), .removed = removed.length(), .inserted = inserted.byteCount()};
    text_ = before.replacing(removed, inserted);
    const std::int64_t insertedNewlines = inserted.metrics().newlines;
    updateLines(line, removedNewlines, insertedNewlines);
    updateLongLines(line, removedNewlines, insertedNewlines, edit);
    if (line < anchor_.line) {
        anchor_.line = std::max(anchor_.line + (insertedNewlines - removedNewlines), line);
    }
}

void Document::edit(ByteRange removed, const Rope& inserted) {
    pendingChanges_.push_back({.range = removed, .text = inserted});
    applyChange(removed, inserted);
}

TextChange Document::pendingChange(std::int32_t index) const {
    const LoggedChange& change = pendingChanges_[static_cast<std::size_t>(index)];
    return {.range = change.range, .text = change.text.string()};
}

void Document::addArriving(ByteRange range, const std::string& text) {
    arriving_.push_back({.range = range, .text = Rope::fromText(text)});
}

void Document::applyArriving() {
    const std::vector<LoggedChange> changes = std::exchange(arriving_, {});
    if (changes.empty()) {
        return;
    }
    const auto moved = [&](ByteOffset offset) {
        std::int64_t shift = 0;
        for (const LoggedChange& change : changes) {
            if (offset < change.range.end || (offset == change.range.end && change.range.isEmpty())) {
                const std::int64_t inside = std::max<std::int64_t>(offset - change.range.start, 0);
                return offset < change.range.start
                           ? offset + shift
                           : change.range.start + shift + std::min(inside, change.text.byteCount());
            }
            shift += change.text.byteCount() - change.range.length();
        }
        return offset + shift;
    };
    Transaction transaction{
        .changes = {}, .selectionsBefore = selections_, .selectionsAfter = {}, .kind = EditKind::Other};
    for (Selection& selection : selections_) {
        selection = {.anchor = moved(selection.anchor), .head = moved(selection.head), .goalX = {}};
    }
    std::int64_t shift = 0;
    for (const LoggedChange& change : changes) {
        const ByteRange current{.start = change.range.start + shift, .end = change.range.end + shift};
        transaction.changes.push_back(
            {.start = current.start, .removed = text_.slice(current), .inserted = change.text});
        applyChange(current, change.text);
        shift += change.text.byteCount() - change.range.length();
    }
    const auto wholeCharacter = [&](ByteOffset offset) {
        while (offset > ByteOffset{0} && isInsideCharacter(offset)) {
            offset = offset - 1;
        }
        return offset;
    };
    for (Selection& selection : selections_) {
        selection = {.anchor = wholeCharacter(selection.anchor), .head = wholeCharacter(selection.head), .goalX = {}};
    }
    normalizeSelections();
    transaction.selectionsAfter = selections_;
    record(std::move(transaction));
}

bool Document::isInsideCharacter(ByteOffset offset) const {
    const Rope::Chunk chunk = text_.chunk(offset);
    if (chunk.text.empty()) {
        return false;
    }
    return (static_cast<unsigned char>(chunk.text[static_cast<std::size_t>(offset - chunk.start)]) & 0xC0U) == 0x80U;
}

void Document::replaceFromElsewhere(const std::string& text) {
    const std::string before = text_.string();
    const auto [oldStart, newStart] = std::ranges::mismatch(before, text);
    auto start = std::distance(before.begin(), oldStart);
    while (start > 0 && isInsideCharacter({start})) {
        --start;
    }
    const std::string_view oldRest = std::string_view(before).substr(static_cast<std::size_t>(start));
    const std::string_view newRest = std::string_view(text).substr(static_cast<std::size_t>(start));
    std::size_t same = 0;
    while (same < std::min(oldRest.size(), newRest.size()) &&
           oldRest[oldRest.size() - 1 - same] == newRest[newRest.size() - 1 - same]) {
        ++same;
    }
    while (same > 0 && isInsideCharacter(ByteOffset{static_cast<std::int64_t>(before.size() - same)})) {
        --same;
    }
    if (oldRest.size() == same && newRest.size() == same) {
        return;
    }
    addArriving({.start = {start}, .end = {static_cast<std::int64_t>(before.size() - same)}},
                std::string(newRest.substr(0, newRest.size() - same)));
    applyArriving();
}

void Document::applyTransaction(const std::vector<std::pair<ByteRange, Rope>>& replacements, EditKind kind) {
    Transaction transaction{.changes = {}, .selectionsBefore = selections_, .selectionsAfter = {}, .kind = kind};
    std::vector<Selection> updated;
    std::int64_t shift = 0;
    for (const auto& [range, inserted] : replacements) {
        const ByteRange current{.start = range.start + shift, .end = range.end + shift};
        if (!current.isEmpty() || inserted.byteCount() > 0) {
            transaction.changes.push_back(
                {.start = current.start, .removed = text_.slice(current), .inserted = inserted});
            edit(current, inserted);
        }
        const ByteOffset caret = current.start + inserted.byteCount();
        updated.push_back({.anchor = caret, .head = caret, .goalX = {}});
        shift += inserted.byteCount() - range.length();
    }
    selections_ = std::move(updated);
    primary_ = std::min(primary_, selectionCount() - 1);
    normalizeSelections();
    transaction.selectionsAfter = selections_;
    if (!transaction.changes.empty()) {
        record(std::move(transaction));
    }
}

void Document::record(Transaction transaction) {
    redo_.clear();
    const bool continues = !undo_.empty() && transaction.kind != EditKind::Other &&
                           undo_.back().kind == transaction.kind &&
                           undo_.back().selectionsAfter == transaction.selectionsBefore;
    if (!continues) {
        undo_.push_back(std::move(transaction));
        return;
    }
    Transaction& previous = undo_.back();
    previous.selectionsAfter = std::move(transaction.selectionsAfter);
    Change& last = previous.changes.back();
    const Change& added = transaction.changes.front();
    const bool extendsLast = previous.changes.size() == 1 && transaction.changes.size() == 1 &&
                             transaction.kind == EditKind::Typing && added.removed.byteCount() == 0 &&
                             added.start == last.start + last.inserted.byteCount();
    if (extendsLast) {
        last.inserted = last.inserted.replacing({.start = last.inserted.endOffset(), .end = last.inserted.endOffset()},
                                                added.inserted);
    } else {
        std::ranges::move(transaction.changes, std::back_inserter(previous.changes));
    }
}

void Document::undo() {
    cancelMarkedText();
    if (undo_.empty()) {
        return;
    }
    Transaction transaction = std::move(undo_.back());
    undo_.pop_back();
    for (const Change& change : std::views::reverse(transaction.changes)) {
        edit({.start = change.start, .end = change.start + change.inserted.byteCount()}, change.removed);
    }
    selections_ = transaction.selectionsBefore;
    primary_ = std::min(primary_, selectionCount() - 1);
    redo_.push_back(std::move(transaction));
}

void Document::redo() {
    cancelMarkedText();
    if (redo_.empty()) {
        return;
    }
    Transaction transaction = std::move(redo_.back());
    redo_.pop_back();
    for (const Change& change : transaction.changes) {
        edit({.start = change.start, .end = change.start + change.removed.byteCount()}, change.inserted);
    }
    selections_ = transaction.selectionsAfter;
    primary_ = std::min(primary_, selectionCount() - 1);
    undo_.push_back(std::move(transaction));
}

void Document::insertText(const std::string& text) {
    cancelMarkedText();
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
    applyTransaction(replacements, contains(text, '\n') || text.size() > 16 ? EditKind::Other : EditKind::Typing);
}

void Document::paste(const std::string& text) {
    insertText(withLineEndings(text, lineEnding_));
}

void Document::insertNewline() {
    cancelMarkedText();
    std::vector<std::pair<ByteRange, Rope>> replacements;
    replacements.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const ByteOffset lineStart = text_.lineStart(text_.line(range.start));
        ByteOffset indentEnd = lineStart;
        while (indentEnd < range.start && classify(characterAt(text_, indentEnd).character) == CharacterClass::Space) {
            indentEnd = nextCharacterBoundary(text_, indentEnd);
        }
        replacements.emplace_back(range, Rope::fromText(std::string(lineBreak(lineEnding_)) +
                                                        text_.string({.start = lineStart, .end = indentEnd})));
    }
    applyTransaction(replacements, EditKind::Other);
}

void Document::insertIndent() {
    cancelMarkedText();
    std::vector<std::pair<ByteRange, Rope>> replacements;
    replacements.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        std::string indent = "\t";
        if (!indentation_.usesTabs) {
            const LayoutMetrics columns{
                .cellWidth = 1, .wideWidth = 2, .tabColumns = metrics_.tabColumns, .wrapWidth = 0};
            const ByteOffset lineStart = text_.lineStart(text_.line(range.start));
            const auto column =
                static_cast<int>(measureWidth(text_, {.start = lineStart, .end = range.start}, 0, columns));
            indent = std::string(static_cast<std::size_t>(indentation_.columns - (column % indentation_.columns)), ' ');
        }
        replacements.emplace_back(range, Rope::fromText(indent));
    }
    applyTransaction(replacements, EditKind::Other);
}

void Document::replace(ByteRange range, const std::string& text) {
    commitMarkedText();
    selections_ = {{.anchor = range.start, .head = range.end, .goalX = {}}};
    primary_ = 0;
    applyTransaction({{range, Rope::fromText(text)}}, EditKind::Other);
}

void Document::removeInDirection(Motion motion) {
    cancelMarkedText();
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
    applyTransaction(replacements, EditKind::Deleting);
}

void Document::setMarkedText(const std::string& text, std::int64_t selectedStart, std::int64_t selectedEnd) {
    cancelMarkedText();
    const ByteRange range = selections_[static_cast<std::size_t>(primary_)].range();
    Marked marked{.range = {.start = range.start, .end = range.start + static_cast<std::int64_t>(text.size())},
                  .replaced = text_.slice(range),
                  .selectionsBefore = selections_};
    const Rope composed = Rope::fromText(text);
    edit(range, composed);
    selections_ = {{.anchor = range.start + composed.byte({selectedStart}).value,
                    .head = range.start + composed.byte({selectedEnd}).value,
                    .goalX = {}}};
    primary_ = 0;
    marked_ = std::move(marked);
}

void Document::cancelMarkedText() {
    if (!marked_) {
        return;
    }
    const Marked marked = std::move(*marked_);
    marked_.reset();
    edit(marked.range, marked.replaced);
    selections_ = marked.selectionsBefore;
    primary_ = std::min(primary_, selectionCount() - 1);
}

void Document::commitMarkedText() {
    if (marked_) {
        const std::string text = text_.string(marked_->range);
        cancelMarkedText();
        insertText(text);
    }
}

std::u16string Document::utf16Text(Utf16Range range) const {
    const std::string utf8 = text_.string({.start = text_.byte(range.start), .end = text_.byte(range.end)});
    std::u16string result;
    result.reserve(utf8.size());
    const auto length = static_cast<std::int64_t>(utf8.size());
    for (std::int64_t position = 0; position < length;) {
        const DecodedCharacter decoded = decodeUtf8(utf8.data() + position, length - position);
        if (decoded.character >= 0x10000) {
            const char32_t reduced = decoded.character - 0x10000;
            result.push_back(static_cast<char16_t>(0xD800U + (reduced >> 10U)));
            result.push_back(static_cast<char16_t>(0xDC00U + (reduced & 0x3FFU)));
        } else {
            result.push_back(static_cast<char16_t>(decoded.character));
        }
        position += decoded.bytes;
    }
    return result;
}

} // namespace transom

void transomRetainDocument(transom::Document* document) {
    document->references_.fetch_add(1, std::memory_order_relaxed);
}

void transomReleaseDocument(transom::Document* document) {
    if (document->references_.fetch_sub(1, std::memory_order_acq_rel) == 1) {
        delete document;
    }
}
