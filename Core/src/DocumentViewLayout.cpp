#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include "Finding/MatchList.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <iterator>
#include <limits>
#include <string_view>
#include <utility>

namespace transom {

namespace {

constexpr std::int64_t kLongLineBytes = 4096;
// Finding out how many rows a longer line takes would hold up typing.
constexpr std::int64_t kLongestWrapped = std::int64_t{32} * 1024 * 1024;
// More than fit on a tall screen, since laying out all of them again for every frame would be far too slow.
constexpr std::size_t kLongLinesKept = 256;

} // namespace

DocumentView* DocumentView::create(Document* document) {
    return new DocumentView(document);
}

DocumentView::DocumentView(Document* document) : document_(document), matches_(std::make_unique<MatchList>()) {
    transomRetainDocument(document);
    if (document->views_.empty()) {
        readLines();
    } else {
        // Copying what another view knows is quicker than reading all of a long text again.
        const DocumentView& other = *document->views_.front();
        metrics_ = other.metrics_;
        lines_ = other.lines_;
        // It starts with nothing folded, whatever the other has.
        hiddenChanged({.first = {0}, .end = {rope().lineCount()}});
    }
    document->views_.push_back(this);
}

DocumentView::~DocumentView() {
    std::erase(document_->views_, this);
    transomReleaseDocument(document_);
}

void DocumentView::readLines() {
    lines_ = LineTable();
    if (!isWrapped()) {
        return;
    }
    std::vector<LineInfo> lines;
    lines.reserve(static_cast<std::size_t>(rope().lineCount()));
    std::int64_t length = 0;
    const auto endLine = [&] {
        const LineIndex line{std::ssize(lines)};
        lines.push_back(infoOf(line, length));
        length = 0;
    };
    MissingText gap = rope().nextMissing({0});
    for (ByteOffset offset{0}; offset < rope().endOffset();) {
        if (gap.isFound && gap.range.start == offset) {
            const std::int64_t each = gap.range.length() / (gap.newlines + 1);
            for (std::int64_t line = 0; line < gap.newlines; ++line) {
                length += each;
                endLine();
            }
            length += each;
            offset = gap.range.end;
            gap = rope().nextMissing(offset);
            continue;
        }
        const std::string_view chunk = rope().chunk(offset).text;
        const char* cursor = chunk.data();
        const char* limit = cursor + chunk.size();
        while (const void* newline = std::memchr(cursor, '\n', static_cast<std::size_t>(limit - cursor))) {
            const char* found = static_cast<const char*>(newline);
            length += found - cursor;
            endLine();
            cursor = found + 1;
        }
        length += limit - cursor;
        offset = offset + static_cast<std::int64_t>(chunk.size());
    }
    endLine();
    lines_.reset(std::move(lines));
}

void DocumentView::startOver() {
    readLines();
    longLines_.clear();
    fragments_.clear();
    folded_.clear();
    foldsToRestore_.clear();
    // The places to search in were the old text's.
    matches_->limit(std::nullopt);
    anchor_ = {};
    selections_ = {Selection{}};
    primary_ = 0;
    isUnsettled_ = false;
    marked_.reset();
}

void DocumentView::textArrived(ByteRange range) {
    const LineIndex first = rope().line(range.start);
    const LineIndex last = rope().line(range.end);
    if (isWrapped()) {
        updateLines(first, last.value - first.value, last.value - first.value);
    }
    std::erase_if(longLines_, [&](LongLine& entry) {
        const bool isTouched = entry.line >= first && entry.line <= last;
        entry.isWhole = entry.isWhole && !isTouched;
        return isTouched && isWrapped();
    });
    matches_->textArrived();
    if (rope().missingBytes() == 0) {
        // One made in a part that was missing can be inside a character.
        isUnsettled_ = true;
        settleSelections();
    }
}

std::int64_t DocumentView::firstRow(LineIndex line) const {
    return isWrapped() ? lines_.firstRow(line) : line.value - folded_.hiddenBefore(line);
}

LineTable::Location DocumentView::locate(std::int64_t row) const {
    if (isWrapped()) {
        return lines_.locate(row);
    }
    return {.line = folded_.lineAt(std::clamp<std::int64_t>(row, 0, rowCount() - 1)), .rowInLine = 0};
}

std::int64_t DocumentView::rowCount() const {
    return isWrapped() ? lines_.rowCount() : rope().lineCount() - folded_.hiddenCount();
}

void DocumentView::linesChanged(const ChangedLines& lines, const LineEdit& edit) {
    const bool isAnyOpened = folded_.textChanged(lines);
    if (isWrapped()) {
        updateLines(lines.first, lines.removedNewlines, lines.insertedNewlines);
        if (isAnyOpened) {
            hiddenChanged({.first = {0}, .end = {rope().lineCount()}});
        }
    }
    updateLongLines(lines.first, lines.removedNewlines, lines.insertedNewlines, edit);
    if (lines.first < anchor_.line) {
        anchor_.line = std::max(anchor_.line + (lines.insertedNewlines - lines.removedNewlines), lines.first);
    }
}

std::int64_t DocumentView::estimatedRows(std::int64_t length) const {
    const double columns = std::max(std::floor(metrics_.wrapWidth / metrics_.cellWidth), 1.0);
    return static_cast<std::int64_t>(std::max(std::ceil(static_cast<double>(length) / columns), 1.0));
}

void DocumentView::setLayoutMetrics(const LayoutMetrics& requested) {
    LayoutMetrics metrics = requested;
    if (rope().longestLine() > kLongestWrapped) {
        metrics.wrapWidth = 0;
    }
    if (metrics == metrics_) {
        return;
    }
    const bool wasWrapped = isWrapped();
    metrics_ = metrics;
    longLines_.clear();
    if (!wasWrapped || !isWrapped()) {
        readLines();
        return;
    }
    lines_.transform({0}, rope().lineCount(), [&](LineIndex /*index*/, LineInfo& line) {
        line.rows = line.isHidden ? 0 : estimatedRows(line.length);
        line.isExact = false;
    });
}

LineInfo DocumentView::infoOf(LineIndex line, std::int64_t length) const {
    const bool isHidden = folded_.isHidden(line);
    return {.length = length, .rows = isHidden ? 0 : estimatedRows(length), .isExact = false, .isHidden = isHidden};
}

double DocumentView::contentWidth() const {
    return isWrapped() ? metrics_.wrapWidth : static_cast<double>(rope().longestLine() + 1) * metrics_.cellWidth;
}

double DocumentView::anchoredTopRow() const {
    return static_cast<double>(firstRow(anchor_.line)) + anchor_.row;
}

void DocumentView::scrollTo(LineIndex line, double row) {
    anchor_ = {.line = std::clamp(line, LineIndex{0}, LineIndex{rope().lineCount() - 1}), .row = std::max(row, 0.0)};
}

std::span<const PieceStart> DocumentView::piecesOf(LineIndex line, const PieceStart& until) {
    const ByteRange range = arrivedLine(line).range;
    if (range.length() < kLongLineBytes) {
        shortLine_ = layoutLine(rope(), range, metrics_);
        return shortLine_;
    }
    auto found = std::ranges::find(longLines_, line, &LongLine::line);
    if (found == longLines_.end()) {
        if (longLines_.size() >= kLongLinesKept) {
            longLines_.erase(longLines_.begin());
        }
        found = longLines_.insert(longLines_.end(), {.line = line, .pieces = {{}}});
    }
    if (!found->isWhole) {
        constexpr PieceStart kEverything{.byte = std::numeric_limits<std::int64_t>::max(),
                                         .x = std::numeric_limits<double>::infinity()};
        found->isWhole = extendLayout(found->pieces, rope(), range, isWrapped() ? kEverything : until, metrics_);
    }
    return found->pieces;
}

bool DocumentView::makeExact(LineIndex line) {
    if (!isWrapped()) {
        return false;
    }
    LineInfo info = lines_.at(line);
    if (info.isExact || info.isHidden) {
        return false;
    }
    const std::int64_t before = info.rows;
    if (arrivedLine(line).isStarted) {
        info.rows = std::ssize(piecesOf(line, {}));
    }
    info.isExact = true;
    lines_.update(line, info);
    return info.rows != before;
}

double DocumentView::layoutViewport(double topRow, double rowsShown, double left, double right) {
    restoreFolds();
    const LineIndex oldAnchor = std::min(anchor_.line, LineIndex{rope().lineCount() - 1});
    std::int64_t anchorRow = firstRow(oldAnchor);
    // Negative while a view is pulled past its top.
    const double lowest = std::min(topRow, 0.0);
    bool isSettled = false;
    while (!isSettled) {
        isSettled = true;
        const auto first = static_cast<std::int64_t>(std::floor(std::max(topRow, 0.0)));
        const auto last = static_cast<std::int64_t>(std::ceil(topRow + rowsShown));
        LineTable::Location location = locate(first);
        std::int64_t row = first - location.rowInLine;
        while (row <= last && row < rowCount()) {
            if (makeExact(location.line)) {
                isSettled = false;
            }
            row += isWrapped() ? lines_.at(location.line).rows : 1;
            location = locate(row);
        }
        const std::int64_t movedAnchorRow = firstRow(oldAnchor);
        topRow = std::max(topRow + static_cast<double>(movedAnchorRow - anchorRow), lowest);
        anchorRow = movedAnchorRow;
    }
    rebuildFragments(topRow, rowsShown, left, right);
    const LineTable::Location top = locate(static_cast<std::int64_t>(std::floor(std::max(topRow, 0.0))));
    anchor_ = {.line = top.line, .row = topRow - static_cast<double>(firstRow(top.line))};
    return topRow;
}

void DocumentView::rebuildFragments(double topRow, double rowsShown, double left, double right) {
    fragments_.clear();
    const auto first = static_cast<std::int64_t>(std::floor(std::max(topRow, 0.0)));
    const std::int64_t last = std::min(static_cast<std::int64_t>(std::ceil(topRow + rowsShown)), rowCount() - 1);
    if (last < first) {
        return;
    }
    prepareLines(first, last);
    for (std::int64_t row = first; row <= last;) {
        const LineTable::Location location = locate(row);
        const ArrivedLine arrived = arrivedLine(location.line);
        const ByteRange line = arrived.range;
        const std::span<const PieceStart> pieces = piecesOf(location.line, {.byte = 0, .x = right});
        const auto piece = [&](std::size_t index) {
            const ByteOffset end = index + 1 < pieces.size() ? line.start + pieces[index + 1].byte : line.end;
            return ByteRange{.start = line.start + pieces[index].byte, .end = end};
        };
        const auto markCut = [&](std::size_t next) {
            fragments_.back().info.isCut = next >= pieces.size() && (arrived.isCut || !arrived.isStarted);
        };
        if (isWrapped()) {
            const std::int64_t firstOfLine = row - location.rowInLine;
            auto index = static_cast<std::size_t>(location.rowInLine);
            if (!arrived.isStarted) {
                // How many rows it takes isn't known, so each is shown as still to come.
                addFragment(location.line, line, row, 0, line.start);
                fragments_.back().info.startsLine = location.rowInLine == 0;
                markCut(1);
                ++row;
                continue;
            }
            for (; index < pieces.size() && row <= last; ++index, ++row) {
                addFragment(location.line, piece(index), firstOfLine + static_cast<std::int64_t>(index),
                            pieces[index].x, line.start);
            }
            markCut(index);
            continue;
        }
        const auto after = std::ranges::upper_bound(pieces, left, {}, &PieceStart::x);
        auto index = static_cast<std::size_t>(std::max<std::ptrdiff_t>(std::distance(pieces.begin(), after) - 1, 0));
        // The first piece carries the gutter's line number, so it's kept when scrolled past.
        if (index > 0) {
            addFragment(location.line, {.start = line.start, .end = line.start}, row, 0, line.start);
        }
        do {
            addFragment(location.line, piece(index), row, pieces[index].x, line.start);
            ++index;
        } while (index < pieces.size() && pieces[index].x < right);
        markCut(index);
        ++row;
    }
}

// Goes over the lines on screen, reading the styles and the guides of only those.
void DocumentView::prepareLines(std::int64_t firstRow, std::int64_t lastRow) {
    std::vector<LineRange> shown;
    for (std::int64_t row = firstRow; row <= lastRow;) {
        const LineTable::Location location = locate(row);
        if (!shown.empty() && shown.back().end == location.line) {
            shown.back().end = location.line + 1;
        } else {
            shown.push_back({.first = location.line, .end = location.line + 1});
        }
        row += (isWrapped() ? lines_.at(location.line).rows : 1) - location.rowInLine;
    }
    document_->prepareStyles(shown);
    findGuides(shown);
}

bool DocumentView::isSelectionMissing() const {
    return std::ranges::any_of(selections_, [&](const Selection& selection) {
        // With nothing selected, it's the whole line that's copied.
        const ArrivedLine line = arrivedLine(rope().line(selection.head));
        return selection.range().isEmpty() ? line.isCut || !line.isStarted : rope().isMissingIn(selection.range());
    });
}

void DocumentView::addFragment(LineIndex line, ByteRange bytes, std::int64_t row, double x, ByteOffset lineStart) {
    FragmentStorage storage;
    const std::string utf8 = rope().string(bytes);
    const auto length = static_cast<std::int64_t>(utf8.size());
    storage.text.reserve(utf8.size());
    const std::vector<StyleSpan> spans = document_->preparedStyles(line);
    auto span = spans.begin();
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
        const DecodedCharacter decoded = decodeUtf8(utf8.data() + position, length - position);
        const std::int64_t byteInLine = offsetInLine + position;
        while (span != spans.end() && span->start + span->length <= byteInLine) {
            ++span;
        }
        const bool isStyled = span != spans.end() && span->start <= byteInLine;
        const auto unit = static_cast<std::int32_t>(storage.text.size());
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
        if (isStyled) {
            const auto units = static_cast<std::int32_t>(storage.text.size()) - unit;
            const bool continues = !storage.styles.empty() && storage.styles.back().style == span->style &&
                                   storage.styles.back().start + storage.styles.back().length == unit;
            if (continues) {
                storage.styles.back().length += units;
            } else {
                storage.styles.push_back({.start = unit, .length = units, .style = span->style});
            }
        }
    }

    std::uint64_t key = 0xCBF29CE484222325U;
    const auto mix = [&key](std::uint64_t value) { key = (key ^ value) * 0x100000001B3U; };
    for (const char16_t unit : storage.text) {
        mix(unit);
    }
    for (const StyleSpan& style : storage.styles) {
        mix((static_cast<std::uint64_t>(style.start) << 32U) | (static_cast<std::uint64_t>(style.length) << 8U) |
            static_cast<std::uint64_t>(style.style));
    }

    storage.info = {
        .line = line,
        .start = bytes.start,
        .end = bytes.end,
        .row = row,
        .x = x,
        .key = key,
        .startsLine = bytes.start == lineStart && x == 0,
        .endsLine = bytes.end == rope().lineEnd(line),
        .isCut = false,
        .isFolded = folded_.isFolded(line),
        .canFold = document_->startsFold(line),
        .guides = guidesOf(line),
    };
    fragments_.push_back(std::move(storage));
}

Fragment DocumentView::fragment(std::int32_t index) const {
    const FragmentStorage& storage = fragments_[static_cast<std::size_t>(index)];
    Fragment fragment = storage.info;
    fragment.text = storage.text.data();
    fragment.textLength = static_cast<std::int32_t>(storage.text.size());
    fragment.styles = storage.styles.data();
    fragment.styleCount = static_cast<std::int32_t>(storage.styles.size());
    return fragment;
}

ByteOffset DocumentView::offsetInFragment(std::int32_t index, std::int32_t utf16Units) const {
    const FragmentStorage& storage = fragments_[static_cast<std::size_t>(index)];
    if (std::cmp_greater_equal(utf16Units, storage.text.size())) {
        return storage.info.end;
    }
    const std::int32_t units = std::max(utf16Units, 0);
    const std::int32_t bytes = storage.byteAtUnit.empty() ? units : storage.byteAtUnit[static_cast<std::size_t>(units)];
    return storage.info.start + bytes;
}

std::int32_t DocumentView::utf16InFragment(std::int32_t index, ByteOffset offset) const {
    const FragmentStorage& storage = fragments_[static_cast<std::size_t>(index)];
    const std::int64_t bytes =
        std::clamp<std::int64_t>(offset - storage.info.start, 0, storage.info.end - storage.info.start);
    if (storage.byteAtUnit.empty()) {
        // The last character can still be longer than one byte.
        return static_cast<std::int32_t>(std::min(bytes, static_cast<std::int64_t>(storage.text.size())));
    }
    const auto found = std::ranges::lower_bound(storage.byteAtUnit, static_cast<std::int32_t>(bytes));
    return static_cast<std::int32_t>(std::distance(storage.byteAtUnit.begin(), found));
}

RowPosition DocumentView::position(ByteOffset offset) {
    const LineIndex own = rope().line(offset);
    const LineIndex line = folded_.shownAtOrBefore(own);
    if (line != own) {
        offset = document_->visibleEnd(line);
    }
    makeExact(line);
    const ByteRange range = arrivedLine(line).range;
    offset = std::clamp(offset, range.start, range.end);
    const std::int64_t byte = offset - range.start;
    const std::span<const PieceStart> pieces = piecesOf(line, {.byte = byte, .x = 0});
    const auto after = std::ranges::upper_bound(pieces, byte, {}, &PieceStart::byte);
    const auto index = std::distance(pieces.begin(), after) - 1;
    const PieceStart piece = pieces[static_cast<std::size_t>(index)];
    const double width = measureWidth(rope(), {.start = range.start + piece.byte, .end = offset}, piece.x, metrics_);
    return {.row = firstRow(line) + (isWrapped() ? index : 0), .x = piece.x + width};
}

ByteOffset DocumentView::offsetAt(std::int64_t row, double x) {
    const LineIndex line = locate(row).line;
    makeExact(line);
    const std::int64_t rowInLine = std::max<std::int64_t>(row - firstRow(line), 0);
    const ByteRange range = arrivedLine(line).range;
    const std::span<const PieceStart> pieces = piecesOf(line, {.byte = 0, .x = x});
    std::size_t index = 0;
    if (isWrapped()) {
        index = std::min(static_cast<std::size_t>(rowInLine), pieces.size() - 1);
    } else {
        const auto after = std::ranges::upper_bound(pieces, x, {}, &PieceStart::x);
        index = static_cast<std::size_t>(std::max<std::ptrdiff_t>(std::distance(pieces.begin(), after) - 1, 0));
    }
    const bool isLast = index + 1 == pieces.size();
    const ByteOffset start = range.start + pieces[index].byte;
    const ByteOffset end = isLast ? range.end : range.start + pieces[index + 1].byte;
    const ByteOffset offset = offsetAtWidth(rope(), {.start = start, .end = end}, pieces[index].x, x, metrics_);
    // The end of a wrapped row is the start of the next one, so stop a character short of it.
    if (!isLast && offset == end && isWrapped()) {
        return previousCharacterBoundary(rope(), offset);
    }
    if (isLast && offset == end && offset > start && characterBefore(rope(), offset).character == '\r') {
        return offset - 1;
    }
    return offset;
}

void DocumentView::updateLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines) {
    std::vector<LineInfo> replacement;
    replacement.reserve(static_cast<std::size_t>(insertedNewlines) + 1);
    ByteOffset start = rope().lineStart(first);
    for (std::int64_t index = 0; index <= insertedNewlines; ++index) {
        const LineIndex line = first + index;
        const ByteOffset end = rope().lineEnd(line);
        const std::int64_t length = std::max<std::int64_t>(end - start, 0);
        replacement.push_back(infoOf(line, length));
        start = end + 1;
    }
    lines_.replace(first, removedNewlines + 1, replacement);
}

void DocumentView::updateLongLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines,
                                   const LineEdit& edit) {
    std::erase_if(longLines_, [&](const LongLine& entry) {
        const bool isEdited = entry.line >= first && entry.line <= first + removedNewlines;
        return isEdited && (removedNewlines > 0 || insertedNewlines > 0);
    });
    for (LongLine& entry : longLines_) {
        if (entry.line > first) {
            entry.line = entry.line + (insertedNewlines - removedNewlines);
        } else if (entry.line == first) {
            if (isWrapped()) {
                updateLineLayout(entry.pieces, rope(), arrivedLine(first).range, edit, metrics_);
                continue;
            }
            // Only what's from here to the right edge is laid out again, however long the line is.
            const auto edited = std::ranges::lower_bound(entry.pieces, edit.start, {}, &PieceStart::byte);
            const auto kept = std::max<std::ptrdiff_t>(std::distance(entry.pieces.begin(), edited) - 1, 1);
            entry.pieces.resize(static_cast<std::size_t>(kept));
            entry.isWhole = false;
        }
    }
}

} // namespace transom

void transomRetainDocumentView(transom::DocumentView* view) {
    view->references_.fetch_add(1, std::memory_order_relaxed);
}

void transomReleaseDocumentView(transom::DocumentView* view) {
    if (view->references_.fetch_sub(1, std::memory_order_acq_rel) == 1) {
        // What was being composed is in the text, so it has to be something undo knows about.
        view->commitMarkedText();
        delete view;
    }
}
