#include "TransomCore/Document.h"

#include "TransomCore/Characters.h"
#include "TransomCore/DocumentView.h"

#include "Comparing/LineChanges.h"
#include "Comparing/LineComparison.h"
#include "Finding/MatchList.h"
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

namespace {

// Enough of a text to tell how the rest of it is written.
constexpr std::int64_t kLinesRead = 5000;

bool contains(const Rope& text, char character) {
    for (ByteOffset offset{0}; offset < text.endOffset();) {
        const std::string_view chunk = text.chunk(offset).text;
        if (chunk.find(character) != std::string_view::npos) {
            return true;
        }
        offset = offset + static_cast<std::int64_t>(chunk.size());
    }
    return false;
}

} // namespace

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

Document::Document() : lineChanges_(std::make_unique<LineChanges>()) {}
Document::~Document() = default;

Document* Document::create() {
    return new Document();
}

void Document::setText(std::string text) {
    showText(Rope::fromText(std::move(text)));
}

void Document::showText(const Rope& text) {
    text_ = text;
    language_ = {};
    highlighter_.reset();
    lineChanges_->stop();
    undo_.clear();
    redo_.clear();
    pendingChanges_.clear();
    arriving_.clear();
    composing_ = nullptr;
    for (DocumentView* view : views_) {
        view->startOver();
    }
}

void Document::takeArrived(const Rope& text, ByteRange range) {
    text_ = text;
    for (DocumentView* view : views_) {
        view->textArrived(range);
    }
}

void Document::readLineEnding() {
    std::int64_t windowsEndings = 0;
    const std::int64_t ended = std::min(text_.lineCount() - 1, kLinesRead);
    for (std::int64_t index = 0; index < ended; ++index) {
        const ByteRange line = lineRange({index});
        if (!line.isEmpty() && characterBefore(text_, line.end).character == '\r') {
            ++windowsEndings;
        }
    }
    lineEnding_ = windowsEndings * 2 > ended ? LineEnding::CrLf : LineEnding::Lf;
}

void Document::readFormat() {
    constexpr std::int64_t kLongestIndent = 256;
    readLineEnding();
    std::int64_t tabbed = 0;
    std::int64_t previous = 0;
    std::array<std::int64_t, 9> steps{};
    const std::int64_t lines = std::min(text_.lineCount(), kLinesRead);
    for (std::int64_t index = 0; index < lines; ++index) {
        const ByteRange line = lineRange({index});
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
    if (!SaveScan::hasOnlyEndings(text_, ending)) {
        replaceKeepingLines(Rope::fromText(withLineEndings(text_.string(), ending)));
    }
}

void Document::replaceKeepingLines(const Rope& text) {
    Transaction transaction{.changes = {{.start = {0}, .removed = text_, .inserted = text}},
                            .selectionsBefore = {},
                            .selectionsAfter = {},
                            .kind = EditKind::Other,
                            .keepsLines = true};
    editKeepingLines({.start = {0}, .end = text_.endOffset()}, transaction.changes.front().inserted);
    record(std::move(transaction));
}

SaveScan SaveScan::of(const Rope& text, const SaveRules& rules) {
    SaveScan scan;
    scan.text_ = text;
    scan.rules_ = rules;
    if (rules.convertsLineEndings && !hasOnlyEndings(text, rules.lineEnding)) {
        scan.converted_ = Rope::fromText(Document::withLineEndings(text.string(), rules.lineEnding));
    }
    if (rules.trimsLineEnds) {
        scan.trailingSpaces_ = trailingSpaces(scan.converted_.value_or(text));
    }
    return scan;
}

bool Document::prepareToSave(const SaveScan& scan, SaveReason reason) {
    if (isComposing() || !scan.text_.isSameTree(text_)) {
        return false;
    }
    if (reason != SaveReason::Asked && canRedo()) {
        return true;
    }
    const SaveRules& rules = scan.rules_;
    if (rules.convertsLineEndings) {
        lineEnding_ = rules.lineEnding;
    }
    if (scan.converted_) {
        replaceKeepingLines(*scan.converted_);
    }
    Transaction transaction{
        .changes = {}, .selectionsBefore = {}, .selectionsAfter = {}, .kind = EditKind::Tidying, .keepsLines = false};
    const auto change = [&](ByteRange range, const Rope& inserted) {
        transaction.changes.push_back({.start = range.start, .removed = text_.slice(range), .inserted = inserted});
        edit(range, inserted, nullptr);
    };
    const std::vector<LineIndex> kept = reason == SaveReason::Paused ? linesWithCursors() : std::vector<LineIndex>{};
    const auto isKept = [&](ByteOffset offset) { return std::ranges::binary_search(kept, lineOf(offset)); };
    if (rules.trimsLineEnds) {
        std::int64_t removed = 0;
        std::vector<ByteRange> found = scan.trailingSpaces_;
        std::erase_if(found, [&](const ByteRange& spaces) { return isKept(spaces.start) || isInString(spaces.start); });
        for (const ByteRange& spaces : found) {
            change({.start = spaces.start - removed, .end = spaces.end - removed}, {});
            removed += spaces.length();
        }
    }
    const ByteOffset end = text_.endOffset();
    const bool lacksNewline = end > ByteOffset{0} && characterBefore(text_, end).character != '\n';
    if (rules.endsWithNewline && lacksNewline && !isKept(end)) {
        change({.start = end, .end = end}, Rope::fromText(std::string(lineBreak(lineEnding_))));
    }
    settleViews();
    if (!transaction.changes.empty()) {
        record(std::move(transaction));
    }
    return true;
}

std::vector<LineIndex> Document::linesWithCursors() const {
    std::vector<LineIndex> lines;
    for (const DocumentView* view : views_) {
        for (const Selection& selection : view->selections_) {
            lines.push_back(lineOf(selection.anchor));
            lines.push_back(lineOf(selection.head));
        }
    }
    std::ranges::sort(lines);
    return lines;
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

std::vector<ByteRange> SaveScan::trailingSpaces(const Rope& text) {
    const auto isSpace = [](char character) { return character == ' ' || character == '\t'; };
    std::vector<ByteRange> found;
    const auto takeSpacesBefore = [&](ByteOffset end) {
        ByteOffset start = end;
        while (start > ByteOffset{0}) {
            const Rope::Chunk chunk = text.chunk(start - 1);
            auto position = static_cast<std::size_t>(start - chunk.start);
            while (position > 0 && isSpace(chunk.text[position - 1])) {
                --position;
            }
            start = chunk.start + static_cast<std::int64_t>(position);
            if (position > 0) {
                break;
            }
        }
        found.push_back({.start = start, .end = end});
    };
    char before = '\n';
    for (ByteOffset offset{0}; offset < text.endOffset();) {
        const std::string_view chunk = text.chunk(offset).text;
        // Looking for one character is many times faster than for either of two, and few files have returns.
        const std::string_view endings = chunk.find('\r') != std::string_view::npos ? "\r\n" : "\n";
        const auto nextEnding = [&](std::size_t from) {
            return endings.size() == 1 ? chunk.find('\n', from) : chunk.find_first_of(endings, from);
        };
        for (std::size_t position = nextEnding(0); position != std::string_view::npos;
             position = nextEnding(position + 1)) {
            if (isSpace(position > 0 ? chunk[position - 1] : before)) {
                takeSpacesBefore(offset + static_cast<std::int64_t>(position));
            }
        }
        before = chunk.back();
        offset = offset + static_cast<std::int64_t>(chunk.size());
    }
    if (isSpace(before)) {
        takeSpacesBefore(text.endOffset());
    }
    return found;
}

bool SaveScan::hasOnlyEndings(const Rope& text, LineEnding ending) {
    std::int64_t returns = 0;
    char before = '\0';
    for (ByteOffset offset{0}; offset < text.endOffset();) {
        const std::string_view chunk = text.chunk(offset).text;
        returns += std::ranges::count(chunk, '\r');
        if (ending == LineEnding::Lf && returns > 0) {
            return false;
        }
        for (std::size_t position = ending == LineEnding::Lf ? std::string_view::npos : chunk.find('\n');
             position != std::string_view::npos; position = chunk.find('\n', position + 1)) {
            if ((position > 0 ? chunk[position - 1] : before) != '\r') {
                return false;
            }
        }
        before = chunk.back();
        offset = offset + static_cast<std::int64_t>(chunk.size());
    }
    return ending == LineEnding::Lf || returns == text.metrics().newlines;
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
    prepareStyles(std::vector<LineRange>{{.first = first, .end = end}});
}

void Document::prepareStyles(const std::vector<LineRange>& shown) {
    if (highlighter_) {
        highlighter_->prepare(text_, shown);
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

std::vector<Fold> Document::foldsIn(LineRange lines) const {
    return highlighter_ ? highlighter_->folds(text_, lines.first, lines.end) : std::vector<Fold>();
}

std::optional<LineIndex> Document::foldEnd(LineIndex line) const {
    const std::vector<Fold> folds = foldsIn({.first = line, .end = line + 1});
    return folds.empty() ? std::nullopt : std::optional(folds.front().lastHidden);
}

bool Document::hasCurrentTree() const {
    return highlighter_ && highlighter_->currentTree() != nullptr;
}

bool Document::startsFold(LineIndex line) const {
    return highlighter_ && highlighter_->startsFold(line);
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
    const auto isAtLineEnd = [&](ByteOffset offset) {
        return offset == text_.endOffset() || offset == text_.lineEnd(text_.line(offset)) ||
               offset == visibleEnd(text_.line(offset));
    };
    const ChangedLines lines{.first = line,
                             .removedNewlines = removedNewlines,
                             .insertedNewlines = inserted.metrics().newlines,
                             .isBeforeCode = isBeforeCode(removed.start),
                             .startsAtLineEnd = isAtLineEnd(removed.start),
                             .endsAtLineEnd = isAtLineEnd(removed.end)};
    text_ = before.replacing(removed, inserted);
    highlightChange(before, removed, inserted.byteCount());
    lineChanges_->textChanged(before, text_, lines);
    for (DocumentView* view : views_) {
        view->linesChanged(lines, edit);
        view->matches_->textChanged(removed, inserted.byteCount());
        view->moveWaiting(removed, inserted.byteCount());
        if (view != editor) {
            view->moveSelections(removed, inserted.byteCount());
        }
    }
}

bool Document::isBeforeCode(ByteOffset offset) const {
    constexpr std::int64_t kLongestIndent = 512;
    const ByteOffset start = text_.lineStart(text_.line(offset));
    return offset - start <= kLongestIndent &&
           text_.string({.start = start, .end = offset}).find_first_not_of(" \t") == std::string::npos;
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
    std::vector<std::vector<Fold>> folds;
    folds.reserve(views_.size());
    for (const DocumentView* view : views_) {
        places.push_back(view->places());
        folds.push_back(view->folded_.folds());
    }
    edit(removed, inserted, nullptr);
    for (std::size_t index = 0; index < views_.size(); ++index) {
        views_[index]->takePlaces(places[index]);
        views_[index]->hide(folds[index]);
    }
}

void Document::settleViews() {
    lineChanges_->settle(text_);
    for (DocumentView* view : views_) {
        view->settleSelections();
        view->matches_->settle(text_);
    }
}

void Document::compareWith(const Rope& before) {
    lineChanges_->compareWith(before);
}

void Document::stopComparing() {
    lineChanges_->stop();
}

bool Document::isComparing() const {
    return lineChanges_->isComparing();
}

Rope Document::comparedText() const {
    return lineChanges_->before();
}

bool Document::needsCompareJob() const {
    return lineChanges_->needsJob();
}

CompareJob* Document::startCompareJob() {
    return lineChanges_->startJob(text_);
}

void Document::finishCompareJob(CompareJob* job) {
    lineChanges_->finishJob(*job, text_);
}

std::int64_t Document::lineChangeCount() const {
    return lineChanges_->count();
}

LineChange Document::lineChange(std::int64_t index) const {
    return lineChanges_->at(index);
}

std::int64_t Document::firstLineChangeReaching(LineIndex line) const {
    return lineChanges_->firstReaching(line);
}

LineIndex Document::markedLine(const LineChange& change) const {
    return std::min(change.lines.first, LineIndex{text_.metrics().newlines});
}

ByteRange Document::bytesOf(const LineChange& change) const {
    return changedBytes(comparedText(), text_, change).now;
}

Rope Document::textBefore(const LineChange& change) const {
    const Rope before = comparedText();
    return before.slice(changedBytes(before, text_, change).before);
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
    bool changesEndings = false;
    for (const LoggedChange& change : changes) {
        const ByteRange current{.start = change.range.start + shift, .end = change.range.end + shift};
        transaction.changes.push_back(
            {.start = current.start, .removed = text_.slice(current), .inserted = change.text});
        applyChange(current, change.text, nullptr);
        shift += change.text.byteCount() - change.range.length();
        changesEndings = changesEndings || contains(change.text, '\r') ||
                         contains(transaction.changes.back().removed, '\r') ||
                         (lineEnding_ == LineEnding::CrLf && contains(change.text, '\n'));
    }
    settleViews();
    // Another program can write the whole file with other line endings, and what's typed next has to match.
    if (changesEndings && text_.lineCount() > 1) {
        readLineEnding();
    }
    record(std::move(transaction));
}

void Document::replaceFromElsewhere(const Rope& text) {
    const Rope before = text_;
    const ByteOffset differs{Rope::sameStart(before, text)};
    const std::int64_t start = std::min(before.boundary(differs), text.boundary(differs)).value;
    const std::int64_t shorter = std::min(before.byteCount(), text.byteCount());
    std::int64_t end = std::min(Rope::sameEnd(before, text), shorter - start);
    while (before.boundary(before.endOffset() - end) != before.endOffset() - end) {
        --end;
    }
    const ByteRange removed{.start = {start}, .end = before.endOffset() - end};
    const ByteRange added{.start = {start}, .end = text.endOffset() - end};
    if (removed.isEmpty() && added.isEmpty()) {
        return;
    }
    arriving_.push_back({.range = removed, .text = text.slice(added)});
    applyArriving();
    // The same text, and the one that whoever sent it holds too.
    text_ = text;
}

void Document::finishCollecting(std::vector<Selection> selectionsBefore, std::vector<Selection> selectionsAfter) {
    std::vector<Transaction> collected = std::exchange(collected_, std::nullopt).value_or(std::vector<Transaction>{});
    if (collected.empty()) {
        return;
    }
    Transaction whole{.changes = {},
                      .selectionsBefore = std::move(selectionsBefore),
                      .selectionsAfter = std::move(selectionsAfter),
                      .kind = collected.front().kind,
                      .keepsLines = false};
    for (Transaction& each : collected) {
        whole.kind = each.kind == whole.kind ? whole.kind : EditKind::Other;
        std::ranges::move(each.changes, std::back_inserter(whole.changes));
    }
    record(std::move(whole));
}

void Document::record(Transaction transaction) {
    redo_.clear();
    if (collected_) {
        collected_->push_back(std::move(transaction));
        return;
    }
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
