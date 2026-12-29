#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <iterator>
#include <string_view>
#include <utility>

namespace transom {

namespace {

constexpr std::int64_t kLongLineBytes = 4096;
// More than fit on a tall screen, since laying out all of them again for every frame would be far too slow.
constexpr std::size_t kLongLinesKept = 256;

bool contains(std::string_view text, char character) {
    return text.find(character) != std::string_view::npos;
}

} // namespace

DocumentView* DocumentView::create(Document* document) {
    return new DocumentView(document);
}

DocumentView::DocumentView(Document* document) : document_(document) {
    transomRetainDocument(document);
    if (document->views_.empty()) {
        readLines();
    } else {
        // Copying what another view knows is quicker than reading all of a long text again.
        const DocumentView& other = *document->views_.front();
        metrics_ = other.metrics_;
        lines_ = other.lines_;
    }
    document->views_.push_back(this);
}

DocumentView::~DocumentView() {
    std::erase(document_->views_, this);
    transomReleaseDocument(document_);
}

void DocumentView::readLines() {
    std::vector<LineInfo> lines;
    lines.reserve(static_cast<std::size_t>(rope().lineCount()));
    std::int64_t length = 0;
    for (ByteOffset offset{0}; offset < rope().endOffset();) {
        const std::string_view chunk = rope().chunk(offset).text;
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
}

void DocumentView::startOver() {
    readLines();
    longLines_.clear();
    fragments_.clear();
    anchor_ = {};
    selections_ = {Selection{}};
    primary_ = 0;
    isUnsettled_ = false;
    marked_.reset();
}

void DocumentView::linesChanged(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines,
                                const LineEdit& edit) {
    updateLines(first, removedNewlines, insertedNewlines);
    updateLongLines(first, removedNewlines, insertedNewlines, edit);
    if (first < anchor_.line) {
        anchor_.line = std::max(anchor_.line + (insertedNewlines - removedNewlines), first);
    }
}

std::uint32_t DocumentView::estimatedRows(std::uint32_t length) const {
    if (metrics_.wrapWidth <= 0) {
        return 1;
    }
    const double columns = std::max(std::floor(metrics_.wrapWidth / metrics_.cellWidth), 1.0);
    return static_cast<std::uint32_t>(std::max(std::ceil(length / columns), 1.0));
}

void DocumentView::setLayoutMetrics(const LayoutMetrics& metrics) {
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

double DocumentView::contentWidth() const {
    return metrics_.wrapWidth > 0 ? metrics_.wrapWidth
                                  : static_cast<double>(lines_.longestLine() + 1) * metrics_.cellWidth;
}

double DocumentView::anchoredTopRow() const {
    return static_cast<double>(lines_.firstRow(anchor_.line)) + anchor_.row;
}

void DocumentView::scrollTo(LineIndex line, double row) {
    anchor_ = {.line = std::clamp(line, LineIndex{0}, LineIndex{lines_.lineCount() - 1}), .row = std::max(row, 0.0)};
}

std::vector<PieceStart> DocumentView::piecesOf(LineIndex line) {
    const ByteRange range = lineRange(line);
    if (range.length() < kLongLineBytes) {
        return layoutLine(rope(), range, metrics_);
    }
    const auto found = std::ranges::find(longLines_, line, &LongLine::line);
    if (found != longLines_.end()) {
        return found->pieces;
    }
    if (longLines_.size() >= kLongLinesKept) {
        longLines_.erase(longLines_.begin());
    }
    LongLine laidOut{.line = line, .pieces = layoutLine(rope(), range, metrics_)};
    for (ByteOffset offset = range.start; offset < range.end && !laidOut.hasTabs;) {
        const Rope::Chunk chunk = rope().chunk(offset);
        laidOut.hasTabs = contains(chunk.text, '\t');
        offset = chunk.start + static_cast<std::int64_t>(chunk.text.size());
    }
    longLines_.push_back(laidOut);
    return laidOut.pieces;
}

bool DocumentView::makeExact(LineIndex line) {
    LineInfo info = lines_.at(line);
    if (info.isExact) {
        return false;
    }
    const std::uint32_t before = info.rows;
    info.rows = metrics_.wrapWidth > 0 ? static_cast<std::uint32_t>(piecesOf(line).size()) : 1;
    info.isExact = true;
    lines_.update(line, info);
    return info.rows != before;
}

double DocumentView::layoutViewport(double topRow, double rowsShown, double left, double right) {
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
            row += lines_.at(location.line).rows;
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

void DocumentView::rebuildFragments(double topRow, double rowsShown, double left, double right) {
    fragments_.clear();
    const auto first = static_cast<std::int64_t>(std::floor(std::max(topRow, 0.0)));
    const std::int64_t last = std::min(static_cast<std::int64_t>(std::ceil(topRow + rowsShown)), lines_.rowCount() - 1);
    if (last < first) {
        return;
    }
    document_->prepareStyles(lines_.locate(first).line, lines_.locate(last).line + 1);
    for (std::int64_t row = first; row <= last;) {
        const LineTable::Location location = lines_.locate(row);
        const std::vector<PieceStart> pieces = piecesOf(location.line);
        const ByteRange line = lineRange(location.line);
        const auto piece = [&](std::size_t index) {
            const ByteOffset end = index + 1 < pieces.size() ? line.start + pieces[index + 1].byte : line.end;
            return ByteRange{.start = line.start + pieces[index].byte, .end = end};
        };
        if (metrics_.wrapWidth > 0) {
            const std::int64_t firstRow = row - location.rowInLine;
            for (auto index = static_cast<std::size_t>(location.rowInLine); index < pieces.size() && row <= last;
                 ++index, ++row) {
                addFragment(location.line, piece(index), firstRow + static_cast<std::int64_t>(index), 0, line.start);
            }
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
        ++row;
    }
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
        return static_cast<std::int32_t>(bytes);
    }
    const auto found = std::ranges::lower_bound(storage.byteAtUnit, static_cast<std::int32_t>(bytes));
    return static_cast<std::int32_t>(std::distance(storage.byteAtUnit.begin(), found));
}

RowPosition DocumentView::position(ByteOffset offset) {
    const LineIndex line = rope().line(offset);
    makeExact(line);
    const ByteRange range = lineRange(line);
    const std::vector<PieceStart> pieces = piecesOf(line);
    const std::int64_t byte = offset - range.start;
    const auto after = std::ranges::upper_bound(pieces, byte, {}, &PieceStart::byte);
    const auto index = std::distance(pieces.begin(), after) - 1;
    const PieceStart piece = pieces[static_cast<std::size_t>(index)];
    const double width = measureWidth(rope(), {.start = range.start + piece.byte, .end = offset}, piece.x, metrics_);
    const std::int64_t row = lines_.firstRow(line) + (metrics_.wrapWidth > 0 ? index : 0);
    return {.row = row, .x = piece.x + width};
}

ByteOffset DocumentView::offsetAt(std::int64_t row, double x) {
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
    const ByteOffset offset = offsetAtWidth(rope(), {.start = start, .end = end}, pieces[index].x, x, metrics_);
    // The end of a wrapped row is the start of the next one, so stop a character short of it.
    if (!isLast && offset == end && metrics_.wrapWidth > 0) {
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
        const auto length = static_cast<std::uint32_t>(end - start);
        replacement.push_back({.length = length, .rows = estimatedRows(length)});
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
            const ByteRange range = lineRange(first);
            const ByteOffset start = range.start + edit.start;
            entry.hasTabs =
                entry.hasTabs || contains(rope().string({.start = start, .end = start + edit.inserted}), '\t');
            LineEdit described = edit;
            described.lineHasTabs = entry.hasTabs;
            updateLineLayout(entry.pieces, rope(), range, described, metrics_);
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
