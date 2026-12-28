#include "TransomCore/Document.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <memory>
#include <string_view>
#include <utility>

namespace transom {

namespace {

constexpr double kParseBudgetMilliseconds = 2;
constexpr std::int64_t kHighlightedFileBytes = 8 << 20;
constexpr std::int64_t kHighlightedLineBytes = 32 << 10;
constexpr std::int64_t kLongLineBytes = 4096;
constexpr std::size_t kLongLinesKept = 16;

bool contains(std::string_view text, char character) {
    return text.find(character) != std::string_view::npos;
}

} // namespace

Document* Document::create() {
    return new Document();
}

bool Document::openFile(const std::string& path, Language language) {
    const std::unique_ptr<std::FILE, int (*)(std::FILE*)> file(std::fopen(path.c_str(), "rb"), std::fclose);
    if (!file || std::fseek(file.get(), 0, SEEK_END) != 0) {
        return false;
    }
    const long size = std::ftell(file.get());
    std::rewind(file.get());
    std::string contents(static_cast<std::size_t>(std::max(size, 0L)), '\0');
    if (std::fread(contents.data(), 1, contents.size(), file.get()) != contents.size()) {
        return false;
    }
    setText(std::move(contents), language);
    return true;
}

void Document::setText(std::string text, Language language) {
    text_ = Rope::fromText(std::move(text));
    ++revision_;
    std::vector<LineInfo> lines;
    lines.reserve(static_cast<std::size_t>(text_.lineCount()));
    std::int64_t length = 0;
    for (ByteOffset offset{0}; offset < text_.end();) {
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
    folds_.clear();
    fragments_.clear();
    anchor_ = {};
    highlighted_.clear();
    selections_ = {Selection{}};
    primary_ = 0;
    undo_.clear();
    redo_.clear();
    marked_.reset();

    const bool isHighlighted = language == Language::Php && text_.byteCount() <= kHighlightedFileBytes &&
                               lines_.longestLine() <= kHighlightedLineBytes;
    highlighter_ = isHighlighted ? std::make_unique<PhpHighlighter>() : nullptr;
    needsBackgroundParse_ = highlighter_ && !highlighter_->parse(text_, kParseBudgetMilliseconds);
}

std::uint32_t Document::estimatedRows(std::uint32_t length) const {
    if (metrics_.wrapWidth <= 0) {
        return 1;
    }
    const double columns = std::max(std::floor(metrics_.wrapWidth / metrics_.cellWidth), 1.0);
    return static_cast<std::uint32_t>(std::max(std::ceil(length / columns), 1.0));
}

void Document::setLayoutMetrics(const LayoutMetrics& metrics) {
    if (metrics == metrics_) {
        return;
    }
    metrics_ = metrics;
    longLines_.clear();
    lines_.transform([&](LineInfo& line) {
        line.rows = estimatedRows(line.length);
        line.isExact = false;
    });
}

double Document::contentWidth() const {
    return metrics_.wrapWidth > 0 ? metrics_.wrapWidth
                                  : static_cast<double>(lines_.longestLine() + 1) * metrics_.cellWidth;
}

double Document::anchoredTopRow() const {
    return static_cast<double>(lines_.firstRow(anchor_.line)) + anchor_.row;
}

std::vector<PieceStart> Document::piecesOf(LineIndex line) {
    const ByteRange range = lineRange(line);
    if (range.length() < kLongLineBytes) {
        return layoutLine(text_, range, metrics_);
    }
    const auto found = std::ranges::find(longLines_, line, &LongLine::line);
    if (found != longLines_.end()) {
        return found->pieces;
    }
    if (longLines_.size() >= kLongLinesKept) {
        longLines_.erase(longLines_.begin());
    }
    LongLine laidOut{.line = line, .pieces = layoutLine(text_, range, metrics_)};
    for (ByteOffset offset = range.start; offset < range.end && !laidOut.hasTabs;) {
        const Rope::Chunk chunk = text_.chunk(offset);
        laidOut.hasTabs = contains(chunk.text, '\t');
        offset = chunk.start + static_cast<std::int64_t>(chunk.text.size());
    }
    longLines_.push_back(laidOut);
    return laidOut.pieces;
}

bool Document::makeExact(LineIndex line) {
    LineInfo info = lines_.at(line);
    if (info.isExact) {
        return false;
    }
    const std::uint32_t before = info.rows;
    info.rows = metrics_.wrapWidth > 0 ? static_cast<std::uint32_t>(piecesOf(line).size()) : 1;
    info.isExact = true;
    lines_.update(line, info);
    return info.rows != before && !info.isHidden;
}

double Document::layoutViewport(double topRow, double rowsShown, double left, double right) {
    const LineIndex oldAnchor = std::min(anchor_.line, LineIndex{lines_.lineCount() - 1});
    std::int64_t anchorRow = lines_.firstRow(oldAnchor);
    // Negative while a view is pulled past its top.
    const double lowest = std::min(topRow, 0.0);
    bool isSettled = false;
    while (!isSettled) {
        isSettled = true;
        const auto first = static_cast<std::int64_t>(std::floor(std::max(topRow, 0.0)));
        const auto last = static_cast<std::int64_t>(std::ceil(topRow + rowsShown));
        LineTable::Location location = lines_.locate(first);
        std::int64_t row = first - location.rowInLine;
        while (row <= last && row < lines_.rowCount()) {
            if (makeExact(location.line)) {
                isSettled = false;
            }
            row += lines_.at(location.line).visibleRows();
            location = lines_.locate(row);
        }
        const std::int64_t movedAnchorRow = lines_.firstRow(oldAnchor);
        topRow = std::max(topRow + static_cast<double>(movedAnchorRow - anchorRow), lowest);
        anchorRow = movedAnchorRow;
    }
    rebuildFragments(topRow, rowsShown, left, right);
    const LineTable::Location top = lines_.locate(static_cast<std::int64_t>(std::floor(std::max(topRow, 0.0))));
    anchor_ = {.line = top.line, .row = topRow - static_cast<double>(lines_.firstRow(top.line))};
    return topRow;
}

void Document::rebuildFragments(double topRow, double rowsShown, double left, double right) {
    fragments_.clear();
    const auto first = static_cast<std::int64_t>(std::floor(std::max(topRow, 0.0)));
    const std::int64_t last = std::min(static_cast<std::int64_t>(std::ceil(topRow + rowsShown)), lines_.rowCount() - 1);
    if (last < first) {
        return;
    }
    ensureHighlights(lines_.locate(first).line, lines_.locate(last).line + 1);
    for (std::int64_t row = first; row <= last;) {
        const LineTable::Location location = lines_.locate(row);
        const std::vector<PieceStart> pieces = piecesOf(location.line);
        const ByteRange line = lineRange(location.line);
        const LineHighlights& highlights = highlightsOf(location.line);
        const auto piece = [&](std::size_t index) {
            const ByteOffset end = index + 1 < pieces.size() ? line.start + pieces[index + 1].byte : line.end;
            return ByteRange{.start = line.start + pieces[index].byte, .end = end};
        };
        if (metrics_.wrapWidth > 0) {
            const std::int64_t firstRow = row - location.rowInLine;
            for (auto index = static_cast<std::size_t>(location.rowInLine); index < pieces.size() && row <= last;
                 ++index, ++row) {
                addFragment(location.line, piece(index), firstRow + static_cast<std::int64_t>(index), 0, highlights,
                            line.start);
            }
            continue;
        }
        const auto after = std::upper_bound(pieces.begin(), pieces.end(), left,
                                            [](double x, const PieceStart& start) { return x < start.x; });
        auto index = static_cast<std::size_t>(std::max<std::ptrdiff_t>(std::distance(pieces.begin(), after) - 1, 0));
        // The first piece carries the gutter's line number and marks, so it's kept when scrolled past.
        if (index > 0) {
            addFragment(location.line, {.start = line.start, .end = line.start}, row, 0, {}, line.start);
        }
        do {
            addFragment(location.line, piece(index), row, pieces[index].x, highlights, line.start);
            ++index;
        } while (index < pieces.size() && pieces[index].x < right);
        ++row;
    }
}

void Document::addFragment(LineIndex line, ByteRange bytes, std::int64_t row, double x,
                           const LineHighlights& highlights, ByteOffset lineStart) {
    FragmentStorage storage;
    const std::string utf8 = text_.string(bytes);
    const auto length = static_cast<std::int64_t>(utf8.size());
    storage.text.reserve(utf8.size());

    auto span = highlights.spans.begin();
    const std::int64_t offsetInLine = bytes.start - lineStart;
    std::int64_t position = 0;
    const auto beginUnit = [&](std::int64_t byte) {
        const auto unit = static_cast<std::int32_t>(storage.text.size());
        if (!storage.byteAtUnit.empty() || byte != unit) {
            for (auto filled = static_cast<std::int32_t>(storage.byteAtUnit.size()); filled < unit; ++filled) {
                storage.byteAtUnit.push_back(filled);
            }
            storage.byteAtUnit.push_back(static_cast<std::int32_t>(byte));
        }
    };
    while (position < length) {
        const std::int64_t byteInLine = offsetInLine + position;
        while (span != highlights.spans.end() && span->start + span->length <= byteInLine) {
            ++span;
        }
        const bool isStyled = span != highlights.spans.end() && span->start <= byteInLine;
        const StyleId style = isStyled ? span->style : StyleId::Plain;
        const auto unit = static_cast<std::int32_t>(storage.text.size());
        const DecodedCharacter decoded = decodeUtf8(utf8.data() + position, length - position);
        beginUnit(position);
        if (decoded.character >= 0x10000) {
            const char32_t reduced = decoded.character - 0x10000;
            storage.text.push_back(static_cast<char16_t>(0xD800U + (reduced >> 10U)));
            beginUnit(position);
            storage.text.push_back(static_cast<char16_t>(0xDC00U + (reduced & 0x3FFU)));
        } else if (decoded.character < 0x20 && decoded.character != '\t') {
            const bool isLineEnding = decoded.character == '\r' && position + 1 == length;
            // The visible symbols for control characters, one unit each as the originals are.
            storage.text.push_back(isLineEnding ? u'\u200B' : static_cast<char16_t>(0x2400U + decoded.character));
        } else {
            storage.text.push_back(static_cast<char16_t>(decoded.character));
        }
        position += decoded.bytes;
        if (style != StyleId::Plain) {
            const auto units = static_cast<std::int32_t>(storage.text.size()) - unit;
            if (!storage.spans.empty() && storage.spans.back().style == style &&
                storage.spans.back().start + storage.spans.back().length == unit) {
                storage.spans.back().length += units;
            } else {
                storage.spans.push_back({.start = unit, .length = units, .style = style});
            }
        }
    }

    std::uint64_t key = 0xCBF29CE484222325U;
    const auto mix = [&key](std::uint64_t value) { key = (key ^ value) * 0x100000001B3U; };
    for (const char16_t unit : storage.text) {
        mix(unit);
    }
    for (const StyleSpan& styled : storage.spans) {
        mix((static_cast<std::uint64_t>(styled.start) << 32U) | (static_cast<std::uint64_t>(styled.length) << 8U) |
            static_cast<std::uint64_t>(styled.style));
    }

    const LineInfo info = lines_.at(line);
    storage.info = {
        .line = line,
        .start = bytes.start,
        .end = bytes.end,
        .row = row,
        .x = x,
        .key = key,
        .startsLine = bytes.start == lineStart && x == 0,
        .endsLine = bytes.end == text_.lineEnd(line),
        .canFold = highlights.foldEnd.has_value(),
        .isFolded = std::ranges::find(folds_, line, &Fold::start) != folds_.end(),
        .mark = info.mark,
    };
    fragments_.push_back(std::move(storage));
}

Fragment Document::fragment(std::int32_t index) const {
    const FragmentStorage& storage = fragments_[static_cast<std::size_t>(index)];
    Fragment fragment = storage.info;
    fragment.text = storage.text.data();
    fragment.textLength = static_cast<std::int32_t>(storage.text.size());
    fragment.spans = storage.spans.data();
    fragment.spanCount = static_cast<std::int32_t>(storage.spans.size());
    return fragment;
}

ByteOffset Document::offsetInFragment(std::int32_t index, std::int32_t utf16Units) const {
    const FragmentStorage& storage = fragments_[static_cast<std::size_t>(index)];
    if (std::cmp_greater_equal(utf16Units, storage.text.size())) {
        return storage.info.end;
    }
    const std::int32_t units = std::max(utf16Units, 0);
    const std::int32_t bytes = storage.byteAtUnit.empty() ? units : storage.byteAtUnit[static_cast<std::size_t>(units)];
    return storage.info.start + bytes;
}

std::int32_t Document::utf16InFragment(std::int32_t index, ByteOffset offset) const {
    const FragmentStorage& storage = fragments_[static_cast<std::size_t>(index)];
    const std::int64_t bytes =
        std::clamp<std::int64_t>(offset - storage.info.start, 0, storage.info.end - storage.info.start);
    if (storage.byteAtUnit.empty()) {
        return static_cast<std::int32_t>(bytes);
    }
    const auto found = std::ranges::lower_bound(storage.byteAtUnit, static_cast<std::int32_t>(bytes));
    return static_cast<std::int32_t>(std::distance(storage.byteAtUnit.begin(), found));
}

RowPosition Document::position(ByteOffset offset) {
    const LineIndex line = text_.line(offset);
    makeExact(line);
    const ByteRange range = lineRange(line);
    const std::vector<PieceStart> pieces = piecesOf(line);
    const std::int64_t byte = offset - range.start;
    const auto after = std::ranges::upper_bound(pieces, byte, {}, &PieceStart::byte);
    const auto index = std::distance(pieces.begin(), after) - 1;
    const PieceStart piece = pieces[static_cast<std::size_t>(index)];
    const double width = measureWidth(text_, {.start = range.start + piece.byte, .end = offset}, piece.x, metrics_);
    const std::int64_t row = lines_.firstRow(line) + (metrics_.wrapWidth > 0 ? index : 0);
    return {.row = row, .x = piece.x + width};
}

ByteOffset Document::offsetAt(std::int64_t row, double x) {
    const LineIndex line = lines_.locate(row).line;
    makeExact(line);
    const std::int64_t rowInLine = std::max<std::int64_t>(row - lines_.firstRow(line), 0);
    const ByteRange range = lineRange(line);
    const std::vector<PieceStart> pieces = piecesOf(line);
    std::size_t index = 0;
    if (metrics_.wrapWidth > 0) {
        index = std::min(static_cast<std::size_t>(rowInLine), pieces.size() - 1);
    } else {
        const auto after = std::ranges::upper_bound(pieces, x, {}, &PieceStart::x);
        index = static_cast<std::size_t>(std::max<std::ptrdiff_t>(std::distance(pieces.begin(), after) - 1, 0));
    }
    const bool isLast = index + 1 == pieces.size();
    const ByteOffset start = range.start + pieces[index].byte;
    const ByteOffset end = isLast ? range.end : range.start + pieces[index + 1].byte;
    const ByteOffset offset = offsetAtWidth(text_, {.start = start, .end = end}, pieces[index].x, x, metrics_);
    // The end of a wrapped row is the start of the next one, so stop a character short of it.
    if (!isLast && offset == end && metrics_.wrapWidth > 0) {
        return previousCharacterBoundary(text_, offset);
    }
    if (isLast && offset == end && offset > start && characterBefore(text_, offset).character == '\r') {
        return offset - 1;
    }
    return offset;
}

void Document::ensureHighlights(LineIndex first, LineIndex end) {
    if (!highlighter_ || !highlighter_->hasTree()) {
        return;
    }
    constexpr std::int64_t kMargin = 32;
    constexpr std::int64_t kKept = 1024;
    const std::int64_t windowEnd = highlightedFirst_.value + static_cast<std::int64_t>(highlighted_.size());
    if (first.value > windowEnd || end < highlightedFirst_ || highlighted_.size() > kKept || highlighted_.empty()) {
        highlightedFirst_ = first;
        highlighted_.clear();
    }
    if (first < highlightedFirst_) {
        highlighted_.insert(highlighted_.begin(), static_cast<std::size_t>(highlightedFirst_.value - first.value),
                            std::nullopt);
        highlightedFirst_ = first;
    }
    if (std::cmp_less(highlighted_.size(), end.value - highlightedFirst_.value)) {
        highlighted_.resize(static_cast<std::size_t>(end.value - highlightedFirst_.value));
    }

    std::int64_t line = first.value;
    while (line < end.value) {
        const auto slot = static_cast<std::size_t>(line - highlightedFirst_.value);
        if (highlighted_[slot]) {
            ++line;
            continue;
        }
        std::int64_t runEnd = line + 1;
        while (runEnd < end.value && !highlighted_[static_cast<std::size_t>(runEnd - highlightedFirst_.value)]) {
            ++runEnd;
        }
        // Lines scroll into view one at a time, and querying a few more costs little.
        const bool isScrollingDown = runEnd == end.value;
        const std::int64_t queryEnd = isScrollingDown ? std::min(runEnd + kMargin, text_.lineCount()) : runEnd;
        if (std::cmp_less(highlighted_.size(), queryEnd - highlightedFirst_.value)) {
            highlighted_.resize(static_cast<std::size_t>(queryEnd - highlightedFirst_.value));
        }
        auto results = highlighter_->highlights(text_, {line}, {queryEnd});
        for (std::int64_t index = line; index < queryEnd; ++index) {
            highlighted_[static_cast<std::size_t>(index - highlightedFirst_.value)] =
                std::move(results[static_cast<std::size_t>(index - line)]);
        }
        line = runEnd;
    }
}

const LineHighlights& Document::highlightsOf(LineIndex line) const {
    static const LineHighlights kNone;
    const std::int64_t slot = line.value - highlightedFirst_.value;
    if (slot < 0 || std::cmp_greater_equal(slot, highlighted_.size())) {
        return kNone;
    }
    const auto& highlights = highlighted_[static_cast<std::size_t>(slot)];
    return highlights ? *highlights : kNone;
}

void Document::forgetHighlights(LineIndex first, LineIndex end) {
    const std::int64_t from = std::max<std::int64_t>(first.value - highlightedFirst_.value, 0);
    const std::int64_t until =
        std::min(end.value - highlightedFirst_.value, static_cast<std::int64_t>(highlighted_.size()));
    for (std::int64_t slot = from; slot < until; ++slot) {
        highlighted_[static_cast<std::size_t>(slot)].reset();
    }
}

void Document::applyChangedHighlights() {
    for (const ByteRange& range : highlighter_->takeChangedRanges()) {
        forgetHighlights(text_.line(range.start), text_.line(range.end) + 1);
    }
}

std::shared_ptr<ParseJob> Document::startBackgroundParse() {
    needsBackgroundParse_ = false;
    return highlighter_->startJob(text_);
}

void Document::finishBackgroundParse(const std::shared_ptr<ParseJob>& job) {
    if (!highlighter_) {
        return;
    }
    needsBackgroundParse_ = !highlighter_->finishJob(*job, text_, kParseBudgetMilliseconds);
    applyChangedHighlights();
}

void Document::applyChange(ByteRange removed, const Rope& inserted) {
    const Rope before = text_;
    const LineIndex line = before.line(removed.start);
    const std::int64_t removedNewlines = before.line(removed.end).value - line.value;
    const LineEdit edit{
        .start = removed.start - before.lineStart(line), .removed = removed.length(), .inserted = inserted.byteCount()};
    text_ = before.replacing(removed, inserted);
    ++revision_;
    if (highlighter_) {
        highlighter_->noteChange(before, text_, removed, inserted.byteCount());
    }
    const std::int64_t insertedNewlines = inserted.metrics().newlines;
    updateLines(line, removedNewlines, insertedNewlines);
    updateLongLines(line, removedNewlines, insertedNewlines, edit);
    updateFolds(line, removedNewlines, insertedNewlines);

    const std::int64_t slot = line.value - highlightedFirst_.value;
    if (removedNewlines == insertedNewlines) {
        forgetHighlights(line, line + (insertedNewlines + 1));
    } else if (slot >= 0 && std::cmp_less(slot + removedNewlines, highlighted_.size())) {
        const auto position = highlighted_.begin() + static_cast<std::ptrdiff_t>(slot);
        const auto next = highlighted_.erase(position, position + static_cast<std::ptrdiff_t>(removedNewlines) + 1);
        highlighted_.insert(next, static_cast<std::size_t>(insertedNewlines) + 1, std::nullopt);
    } else {
        highlighted_.clear();
    }
    if (line < anchor_.line) {
        anchor_.line = std::max(anchor_.line + (insertedNewlines - removedNewlines), line);
    }
}

void Document::updateLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines) {
    const ChangeMark existing = lines_.at(first).mark;
    std::vector<LineInfo> replacement;
    replacement.reserve(static_cast<std::size_t>(insertedNewlines) + 1);
    ByteOffset start = text_.lineStart(first);
    for (std::int64_t index = 0; index <= insertedNewlines; ++index) {
        const LineIndex line = first + index;
        const ByteOffset end = text_.lineEnd(line);
        const auto length = static_cast<std::uint32_t>(end - start);
        const bool isNew = index > 0 || existing == ChangeMark::Added;
        replacement.push_back({.length = length,
                               .rows = estimatedRows(length),
                               .mark = isNew ? ChangeMark::Added : ChangeMark::Modified});
        start = end + 1;
    }
    lines_.replace(first, removedNewlines + 1, replacement);
}

void Document::updateLongLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines,
                               const LineEdit& edit) {
    std::erase_if(longLines_, [&](const LongLine& entry) {
        const bool isEdited = entry.line >= first && entry.line <= first + removedNewlines;
        return isEdited && (removedNewlines > 0 || insertedNewlines > 0);
    });
    for (LongLine& entry : longLines_) {
        if (entry.line > first) {
            entry.line = entry.line + (insertedNewlines - removedNewlines);
        } else if (entry.line == first) {
            const ByteRange range = lineRange(first);
            const ByteOffset start = range.start + edit.start;
            entry.hasTabs =
                entry.hasTabs || contains(text_.string({.start = start, .end = start + edit.inserted}), '\t');
            LineEdit described = edit;
            described.lineHasTabs = entry.hasTabs;
            updateLineLayout(entry.pieces, text_, range, described, metrics_);
        }
    }
}

void Document::updateFolds(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines) {
    const std::int64_t shift = insertedNewlines - removedNewlines;
    const LineIndex last = first + removedNewlines;
    std::vector<Fold> opened;
    std::erase_if(folds_, [&](const Fold& fold) {
        const bool isInside = first > fold.start && first < fold.end;
        const bool changesLines = shift != 0 && last >= fold.start && first <= fold.end;
        if (isInside || changesLines) {
            opened.push_back(fold);
            return true;
        }
        return false;
    });
    for (Fold& fold : folds_) {
        if (fold.start > last) {
            fold = {.start = fold.start + shift, .end = fold.end + shift};
        }
    }
    for (const Fold& fold : opened) {
        applyFolds(fold.start, std::min(fold.end + std::max<std::int64_t>(shift, 0), LineIndex{lines_.lineCount()}));
    }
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
            applyChange(current, inserted);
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
    finishEditing();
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
        last.inserted =
            last.inserted.replacing({.start = last.inserted.end(), .end = last.inserted.end()}, added.inserted);
    } else {
        std::ranges::move(transaction.changes, std::back_inserter(previous.changes));
    }
}

void Document::finishEditing() {
    if (highlighter_) {
        if (!highlighter_->parse(text_, kParseBudgetMilliseconds)) {
            needsBackgroundParse_ = true;
        }
        applyChangedHighlights();
    }
}

void Document::undo() {
    cancelMarkedText();
    if (undo_.empty()) {
        return;
    }
    Transaction transaction = std::move(undo_.back());
    undo_.pop_back();
    for (auto change = transaction.changes.rbegin(); change != transaction.changes.rend(); ++change) {
        applyChange({.start = change->start, .end = change->start + change->inserted.byteCount()}, change->removed);
    }
    selections_ = transaction.selectionsBefore;
    primary_ = std::min(primary_, selectionCount() - 1);
    redo_.push_back(std::move(transaction));
    finishEditing();
    revealCursors(true);
}

void Document::redo() {
    cancelMarkedText();
    if (redo_.empty()) {
        return;
    }
    Transaction transaction = std::move(redo_.back());
    redo_.pop_back();
    for (const Change& change : transaction.changes) {
        applyChange({.start = change.start, .end = change.start + change.removed.byteCount()}, change.inserted);
    }
    selections_ = transaction.selectionsAfter;
    primary_ = std::min(primary_, selectionCount() - 1);
    undo_.push_back(std::move(transaction));
    finishEditing();
    revealCursors(true);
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
    for (std::size_t index = 0; index < selections_.size(); ++index) {
        replacements.emplace_back(selections_[index].range(), isDistributed ? Rope::fromText(parts[index]) : inserted);
    }
    applyTransaction(replacements, contains(text, '\n') || text.size() > 16 ? EditKind::Other : EditKind::Typing);
}

void Document::insertNewline() {
    cancelMarkedText();
    std::vector<std::pair<ByteRange, Rope>> replacements;
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        const ByteOffset lineStart = text_.lineStart(text_.line(range.start));
        ByteOffset indentEnd = lineStart;
        while (indentEnd < range.start && classify(characterAt(text_, indentEnd).character) == CharacterClass::Space) {
            indentEnd = nextCharacterBoundary(text_, indentEnd);
        }
        replacements.emplace_back(range, Rope::fromText("\n" + text_.string({.start = lineStart, .end = indentEnd})));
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
    applyChange(range, Rope::fromText(text));
    const Rope composed = Rope::fromText(text);
    selections_ = {{.anchor = range.start + composed.byte({selectedStart}).value,
                    .head = range.start + composed.byte({selectedEnd}).value,
                    .goalX = {}}};
    primary_ = 0;
    marked_ = std::move(marked);
    finishEditing();
}

void Document::cancelMarkedText() {
    if (!marked_) {
        return;
    }
    const Marked marked = std::move(*marked_);
    marked_.reset();
    applyChange(marked.range, marked.replaced);
    selections_ = marked.selectionsBefore;
    primary_ = std::min(primary_, selectionCount() - 1);
    finishEditing();
}

void Document::commitMarkedText() {
    if (marked_) {
        const std::string text = text_.string(marked_->range);
        cancelMarkedText();
        insertText(text);
    }
}

void Document::applyFolds(LineIndex first, LineIndex end) {
    lines_.setHidden(first + 1, end, false);
    for (const Fold& fold : folds_) {
        if (fold.start < end && fold.end > first) {
            lines_.setHidden(fold.start + 1, fold.end, true);
        }
    }
}

void Document::toggleFold(LineIndex line) {
    commitMarkedText();
    if (line.value >= lines_.lineCount()) {
        return;
    }
    const auto existing = std::ranges::find(folds_, line, &Fold::start);
    if (existing != folds_.end()) {
        const Fold fold = *existing;
        folds_.erase(existing);
        applyFolds(fold.start, fold.end);
        return;
    }
    ensureHighlights(line, line + 1);
    const std::optional<LineIndex> end = highlightsOf(line).foldEnd;
    if (!end) {
        return;
    }
    folds_.push_back({.start = line, .end = *end});
    applyFolds(line, *end);
    for (Selection& selection : selections_) {
        const LineIndex head = text_.line(selection.head);
        if (head > line && head < *end) {
            selection.anchor = selection.head = text_.lineEnd(line);
        }
    }
    normalizeSelections();
}

void Document::unfoldAround(LineIndex line) {
    while (lines_.at(line).isHidden) {
        const auto fold = std::ranges::find_if(
            folds_, [&](const Fold& candidate) { return candidate.start < line && candidate.end > line; });
        if (fold == folds_.end()) {
            return;
        }
        toggleFold(fold->start);
    }
}

void Document::revealCursors(bool isMovingForward) {
    for (Selection& selection : selections_) {
        const LineIndex line = text_.line(selection.head);
        if (!lines_.at(line).isHidden) {
            continue;
        }
        const bool isExtended = selection.anchor != selection.head;
        std::optional<Fold> outermost;
        for (const Fold& fold : folds_) {
            if (fold.start < line && fold.end > line && (!outermost || fold.start < outermost->start)) {
                outermost = fold;
            }
        }
        if (!outermost) {
            continue;
        }
        selection.head = isMovingForward ? text_.lineStart(outermost->end) : text_.lineEnd(outermost->start);
        if (!isExtended) {
            selection.anchor = selection.head;
        }
    }
}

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
    const auto clamped = [&](ByteOffset offset) { return std::clamp(offset, ByteOffset{0}, text_.end()); };
    selections_ = {{.anchor = clamped(anchor), .head = clamped(head), .goalX = {}}};
    primary_ = 0;
    unfoldAround(text_.line(head));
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

ByteRange Document::wordBeside(ByteOffset offset, bool isBefore) const {
    const auto isWord = [&](ByteOffset position) {
        return position < text_.end() && classify(characterAt(text_, position).character) == CharacterClass::Word;
    };
    ByteRange word{.start = offset, .end = offset};
    if (offset >= text_.end() && !isBefore) {
        return word;
    }
    const ByteOffset inside = isBefore ? previousCharacterBoundary(text_, offset) : offset;
    if (!isWord(inside)) {
        return word;
    }
    word.start = inside;
    while (word.start > ByteOffset{0} && isWord(previousCharacterBoundary(text_, word.start))) {
        word.start = previousCharacterBoundary(text_, word.start);
    }
    while (isWord(word.end)) {
        word.end = nextCharacterBoundary(text_, word.end);
    }
    return word;
}

ByteOffset Document::wordEdge(ByteOffset offset, bool isForward) const {
    const ByteRange line = lineRange(text_.line(offset));
    return isForward ? std::min(nextWordBoundary(text_, offset), line.end)
                     : std::max(previousWordBoundary(text_, offset), line.start);
}

void Document::selectLine(ByteOffset offset) {
    const LineIndex line = text_.line(offset);
    setSelection(text_.lineStart(line), text_.lineStart(line + 1));
}

void Document::selectAll() {
    commitMarkedText();
    selections_ = {{.anchor = {0}, .head = text_.end(), .goalX = {}}};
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
        return text_.end();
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
    revealCursors(isForward);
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
            selection.head = text_.end();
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
