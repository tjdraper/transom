#include "TransomCore/Document.h"

#include "TransomCore/Characters.h"
#include "TransomCore/DocumentView.h"

#include "Highlighting/Highlighter.h"
#include "Languages/LanguageTable.h"

#include <algorithm>
#include <array>
#include <cstdlib>
#include <cstring>
#include <iterator>
#include <ranges>
#include <string_view>
#include <utility>

namespace transom {

std::string_view Document::lineBreak(LineEnding ending) {
    return ending == LineEnding::CrLf ? "\r\n" : "\n";
}

std::string Document::withLineEndings(std::string_view text, LineEnding ending) {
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

Document::Document() = default;
Document::~Document() = default;

Document* Document::create() {
    return new Document();
}

void Document::setText(std::string text) {
    text_ = Rope::fromText(std::move(text));
    language_ = {};
    highlighter_.reset();
    undo_.clear();
    redo_.clear();
    pendingChanges_.clear();
    arriving_.clear();
    composing_ = nullptr;
    for (DocumentView* view : views_) {
        view->startOver();
    }
}

void Document::append(const std::string& text) {
    applyChange({.start = text_.endOffset(), .end = text_.endOffset()}, Rope::fromText(text), nullptr);
}

void Document::readFormat() {
    constexpr std::int64_t kLinesRead = 5000;
    constexpr std::int64_t kLongestIndent = 256;
    std::int64_t windowsEndings = 0;
    std::int64_t tabbed = 0;
    std::int64_t previous = 0;
    std::array<std::int64_t, 9> steps{};
    const std::int64_t lines = std::min(text_.lineCount(), kLinesRead);
    for (std::int64_t index = 0; index < lines; ++index) {
        const ByteRange line = lineRange({index});
        const bool isEnded = index + 1 < text_.lineCount();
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
    lineEnding_ = windowsEndings * 2 > std::min(lines, text_.lineCount() - 1) ? LineEnding::CrLf : LineEnding::Lf;
    const auto* const commonest = std::ranges::max_element(steps);
    if (tabbed > *commonest) {
        indentation_ = {.usesTabs = true};
    } else if (*commonest > 0) {
        indentation_ = {.usesTabs = false, .columns = static_cast<int>(std::distance(steps.cbegin(), commonest))};
    } else {
        indentation_ = {};
    }
}

void Document::convertLineEndings(LineEnding ending) {
    commitMarkedText();
    lineEnding_ = ending;
    const std::string before = text_.string();
    const std::string after = withLineEndings(before, ending);
    if (after == before) {
        return;
    }
    Transaction transaction{.changes = {{.start = {0}, .removed = text_, .inserted = Rope::fromText(after)}},
                            .selectionsBefore = {},
                            .selectionsAfter = {},
                            .kind = EditKind::Other,
                            .keepsLines = true};
    editKeepingLines({.start = {0}, .end = text_.endOffset()}, transaction.changes.front().inserted);
    record(std::move(transaction));
}

void Document::prepareToSave(const SaveRules& rules) {
    commitMarkedText();
    if (rules.convertsLineEndings) {
        convertLineEndings(rules.lineEnding);
    }
    Transaction transaction{
        .changes = {}, .selectionsBefore = {}, .selectionsAfter = {}, .kind = EditKind::Tidying, .keepsLines = false};
    const auto change = [&](ByteRange range, const Rope& inserted) {
        transaction.changes.push_back({.start = range.start, .removed = text_.slice(range), .inserted = inserted});
        edit(range, inserted, nullptr);
    };
    if (rules.trimsLineEnds) {
        std::int64_t removed = 0;
        std::vector<ByteRange> found = trailingSpaces();
        std::erase_if(found, [&](const ByteRange& spaces) { return isInString(spaces.start); });
        for (const ByteRange& spaces : found) {
            change({.start = spaces.start - removed, .end = spaces.end - removed}, {});
            removed += spaces.length();
        }
    }
    const ByteOffset end = text_.endOffset();
    if (rules.endsWithNewline && end > ByteOffset{0} && characterBefore(text_, end).character != '\n') {
        change({.start = end, .end = end}, Rope::fromText(std::string(lineBreak(lineEnding_))));
    }
    settleViews();
    if (!transaction.changes.empty()) {
        record(std::move(transaction));
    }
}

// A string that goes on below ends its line with whatever it holds there, which is part of its value.
bool Document::isInString(ByteOffset offset) {
    const LineIndex line = lineOf(offset);
    const std::int64_t byte = offset - startOf(line);
    const std::vector<StyleSpan> spans = styles(line);
    return std::ranges::any_of(spans, [&](const StyleSpan& span) {
        const bool isString = span.style == StyleId::String || span.style == StyleId::Escape;
        return isString && span.start <= byte && byte < span.start + span.length;
    });
}

std::vector<ByteRange> Document::trailingSpaces() const {
    std::vector<ByteRange> found;
    std::optional<ByteOffset> start;
    for (ByteOffset offset{0}; offset < text_.endOffset();) {
        const std::string_view chunk = text_.chunk(offset).text;
        for (const char character : chunk) {
            if (character == ' ' || character == '\t') {
                start = start.value_or(offset);
            } else if (character != '\r' && character != '\n') {
                start.reset();
            } else if (start) {
                found.push_back({.start = *start, .end = offset});
                start.reset();
            }
            offset = offset + 1;
        }
    }
    if (start) {
        found.push_back({.start = *start, .end = text_.endOffset()});
    }
    return found;
}

bool Document::isTooLargeToHighlight() const {
    constexpr std::int64_t kLargestFile = std::int64_t{8} * 1024 * 1024;
    constexpr std::int64_t kLongestLine = std::int64_t{32} * 1024;
    if (text_.byteCount() > kLargestFile) {
        return true;
    }
    // Lines this long are few, so most of the text is never looked at.
    for (ByteOffset offset{0}; offset + kLongestLine < text_.endOffset();) {
        const LineIndex line = text_.line(offset + kLongestLine);
        if (text_.lineStart(line) <= offset) {
            return true;
        }
        offset = text_.lineStart(line);
    }
    return false;
}

void Document::highlight(Language language) {
    language_ = language;
    const LanguageInfo* info = language.info();
    const bool isHighlighted = info != nullptr && !isTooLargeToHighlight();
    highlighter_ = isHighlighted ? std::make_unique<Highlighter>(info->grammar) : nullptr;
}

bool Document::needsParseJob() const {
    return highlighter_ && highlighter_->needsJob();
}

ParseJob* Document::startParseJob() {
    return highlighter_->startJob(text_);
}

void Document::finishParseJob(ParseJob* job) {
    if (highlighter_) {
        highlighter_->finishJob(*job);
    }
}

void Document::prepareStyles(LineIndex first, LineIndex end) {
    if (highlighter_) {
        highlighter_->prepare(text_, first, end);
    }
}

std::vector<StyleSpan> Document::preparedStyles(LineIndex line) const {
    return highlighter_ ? highlighter_->line(line) : std::vector<StyleSpan>();
}

std::vector<StyleSpan> Document::styles(LineIndex line) {
    prepareStyles(line, line + 1);
    return preparedStyles(line);
}

Language Document::languageAt(ByteOffset offset) {
    if (!highlighter_) {
        return language_;
    }
    prepareStyles(lineOf(offset), lineOf(offset) + 1);
    // One such as a regular expression's has no language of its own, so the one around it counts.
    for (const std::int32_t grammar : highlighter_->tree().grammarsAt(offset) | std::views::reverse) {
        const Language found = Language::withGrammar(grammar);
        if (!found.isPlainText()) {
            return found;
        }
    }
    return language_;
}

std::optional<ByteOffset> Document::matchingBracket(ByteOffset offset) {
    if (!highlighter_ || offset >= text_.endOffset()) {
        return std::nullopt;
    }
    prepareStyles(lineOf(offset), lineOf(offset) + 1);
    const SyntaxTree* tree = highlighter_->currentTree();
    return tree == nullptr ? std::nullopt : tree->matchingBracket(text_, offset);
}

bool Document::isBetweenJsxTags(ByteOffset offset) {
    if (!highlighter_) {
        return false;
    }
    prepareStyles(lineOf(offset), lineOf(offset) + 1);
    return highlighter_->tree().isBetweenJsxTags(offset);
}

std::optional<LineIndex> Document::foldEnd(LineIndex line) {
    if (!highlighter_) {
        return std::nullopt;
    }
    const std::vector<Fold> folds = highlighter_->folds(text_, line, line + 1);
    return folds.empty() ? std::nullopt : std::optional(folds.front().lastHidden);
}

std::string Document::firstLine() const {
    constexpr std::int64_t kLongest = 256;
    return text_.string({.start = {0}, .end = std::min(text_.lineEnd({0}), ByteOffset{kLongest})});
}

ByteOffset Document::visibleEnd(LineIndex line) const {
    const ByteRange range = lineRange(line);
    const bool isReturn = !range.isEmpty() && characterBefore(text_, range.end).character == '\r';
    return isReturn ? range.end - 1 : range.end;
}

void Document::applyChange(ByteRange removed, const Rope& inserted, const DocumentView* editor) {
    const Rope before = text_;
    const LineIndex line = before.line(removed.start);
    const std::int64_t removedNewlines = before.line(removed.end).value - line.value;
    const LineEdit edit{
        .start = removed.start - before.lineStart(line), .removed = removed.length(), .inserted = inserted.byteCount()};
    text_ = before.replacing(removed, inserted);
    highlightChange(before, removed, inserted.byteCount());
    for (DocumentView* view : views_) {
        view->linesChanged(line, removedNewlines, inserted.metrics().newlines, edit);
        if (view != editor) {
            view->moveSelections(removed, inserted.byteCount());
        }
    }
}

void Document::highlightChange(const Rope& before, ByteRange removed, std::int64_t inserted) {
    // A change that could take the text past a limit, or bring it back.
    constexpr std::int64_t kLargeChange = std::int64_t{16} * 1024;
    const bool isLarge = removed.length() > kLargeChange || inserted > kLargeChange;
    if (isLarge && isTooLargeToHighlight()) {
        highlighter_.reset();
    } else if (highlighter_) {
        highlighter_->edit(before, text_, {.removed = removed, .inserted = inserted});
    } else if (isLarge) {
        highlight(language_);
    }
}

void Document::edit(ByteRange removed, const Rope& inserted, const DocumentView* editor) {
    pendingChanges_.push_back({.range = removed, .text = inserted});
    applyChange(removed, inserted, editor);
}

void Document::editKeepingLines(ByteRange removed, const Rope& inserted) {
    std::vector<std::vector<std::pair<DocumentView::Place, DocumentView::Place>>> places;
    places.reserve(views_.size());
    for (const DocumentView* view : views_) {
        places.push_back(view->places());
    }
    edit(removed, inserted, nullptr);
    for (std::size_t index = 0; index < views_.size(); ++index) {
        views_[index]->takePlaces(places[index]);
    }
}

void Document::settleViews() {
    for (DocumentView* view : views_) {
        view->settleSelections();
    }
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
    Transaction transaction;
    std::int64_t shift = 0;
    for (const LoggedChange& change : changes) {
        const ByteRange current{.start = change.range.start + shift, .end = change.range.end + shift};
        transaction.changes.push_back(
            {.start = current.start, .removed = text_.slice(current), .inserted = change.text});
        applyChange(current, change.text, nullptr);
        shift += change.text.byteCount() - change.range.length();
    }
    settleViews();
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

void Document::record(Transaction transaction) {
    redo_.clear();
    const bool isJoining = transaction.kind == EditKind::Following || transaction.kind == EditKind::Tidying;
    if (isJoining && !undo_.empty()) {
        Transaction& previous = undo_.back();
        std::ranges::move(transaction.changes, std::back_inserter(previous.changes));
        previous.selectionsAfter = std::move(transaction.selectionsAfter);
        if (transaction.kind == EditKind::Tidying) {
            previous.kind = EditKind::Other;
        }
        return;
    }
    const bool isRun = transaction.kind == EditKind::Typing || transaction.kind == EditKind::Deleting;
    const bool continues = isRun && !undo_.empty() && undo_.back().kind == transaction.kind &&
                           undo_.back().selectionsAfter == transaction.selectionsBefore;
    if (!continues) {
        undo_.push_back(std::move(transaction));
        return;
    }
    Transaction& previous = undo_.back();
    previous.selectionsAfter = std::move(transaction.selectionsAfter);
    Change& last = previous.changes.back();
    const Change& added = transaction.changes.front();
    const bool extendsLast = transaction.changes.size() == 1 && transaction.kind == EditKind::Typing &&
                             added.removed.byteCount() == 0 && added.start == last.start + last.inserted.byteCount();
    if (extendsLast) {
        last.inserted = last.inserted.replacing({.start = last.inserted.endOffset(), .end = last.inserted.endOffset()},
                                                added.inserted);
    } else {
        std::ranges::move(transaction.changes, std::back_inserter(previous.changes));
    }
}

void Document::undo(DocumentView& view) {
    endComposing(view);
    if (undo_.empty()) {
        return;
    }
    redo_.push_back(std::move(undo_.back()));
    undo_.pop_back();
    remake(redo_.back(), true, view);
}

void Document::redo(DocumentView& view) {
    endComposing(view);
    if (redo_.empty()) {
        return;
    }
    undo_.push_back(std::move(redo_.back()));
    redo_.pop_back();
    remake(undo_.back(), false, view);
}

void Document::remake(const Transaction& transaction, bool isUndoing, DocumentView& view) {
    const std::vector<Selection>& selections = isUndoing ? transaction.selectionsBefore : transaction.selectionsAfter;
    const DocumentView* const editor = selections.empty() ? nullptr : &view;
    const std::size_t count = transaction.changes.size();
    for (std::size_t index = 0; index < count; ++index) {
        const Change& change = transaction.changes[isUndoing ? count - 1 - index : index];
        const Rope& removed = isUndoing ? change.inserted : change.removed;
        const Rope& inserted = isUndoing ? change.removed : change.inserted;
        const ByteRange range{.start = change.start, .end = change.start + removed.byteCount()};
        if (transaction.keepsLines) {
            editKeepingLines(range, inserted);
        } else {
            edit(range, inserted, editor);
        }
    }
    if (editor != nullptr) {
        view.takeSelections(selections);
    }
    settleViews();
}

void Document::endComposing(DocumentView& view) {
    if (composing_ == &view) {
        view.cancelMarkedText();
    } else {
        commitMarkedText();
    }
}

void Document::commitMarkedText() {
    if (composing_ != nullptr) {
        composing_->commitMarkedText();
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
