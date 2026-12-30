#include "TransomCore/ArrivingText.h"

#include <algorithm>
#include <utility>

namespace transom {

namespace {
constexpr std::int64_t kPieceBytes = std::int64_t{1024} * 1024;
// How many requests go unanswered, so that a distant runner always has one to answer.
constexpr std::size_t kPiecesAtOnce = 3;
} // namespace

ArrivingText::ArrivingText(std::int64_t size, std::int64_t lines, const Rope& beginning)
    : isSizeKnown_(true), knowsLines_(true) {
    const std::int64_t bytes = std::max(size, beginning.byteCount());
    const std::int64_t newlines = std::max<std::int64_t>(lines - 1, 0);
    text_ = Rope::missing(bytes, newlines);
    if (std::optional<Rope> filled = text_.filled({0}, {0}, true, beginning, true)) {
        text_ = std::move(*filled);
    }
}

Rope ArrivingText::beginning() const {
    const MissingText gap = text_.nextMissing({0});
    return gap.isFound ? text_.slice({.start = {0}, .end = gap.range.start}) : text_;
}

void ArrivingText::want(LineIndex line) {
    wanted_ = line;
    isWanted_ = true;
}

TextPiece ArrivingText::ask(const TextPiece& piece) {
    asked_.push_back(piece);
    return piece;
}

std::vector<ByteRange> ArrivingText::notAskedFor() const {
    std::vector<ByteRange> asked;
    for (const TextPiece& piece : asked_) {
        if (!piece.isByLine) {
            asked.push_back({.start = piece.start, .end = piece.start + piece.length});
        }
    }
    std::ranges::sort(asked, {}, &ByteRange::start);
    std::vector<ByteRange> needed;
    for (MissingText gap = text_.nextMissing({0}); gap.isFound; gap = text_.nextMissing(gap.range.end)) {
        ByteOffset from = gap.range.start;
        for (const ByteRange& range : asked) {
            if (range.end <= from || range.start >= gap.range.end) {
                continue;
            }
            if (range.start > from) {
                needed.push_back({.start = from, .end = range.start});
            }
            from = range.end;
        }
        if (from < gap.range.end) {
            needed.push_back({.start = from, .end = gap.range.end});
        }
    }
    return needed;
}

TextPiece ArrivingText::wantedPiece(const std::vector<ByteRange>& needed) {
    if (!isWanted_) {
        return {};
    }
    const ArrivedLine line = text_.arrivedLine(wanted_);
    MissingText gap;
    for (MissingText next = text_.nextMissing({0}); next.isFound && next.line <= wanted_;
         next = text_.nextMissing(next.range.end)) {
        gap = next;
    }
    if (!gap.isFound || (line.isStarted && !(line.isCut && line.range.isEmpty()))) {
        isWanted_ = false;
        return {};
    }
    const bool isOnItsWay = std::ranges::none_of(
        needed, [&](const ByteRange& range) { return range.start < gap.range.end && gap.range.start < range.end; });
    if (isOnItsWay) {
        return {};
    }
    isWanted_ = false;
    return {.isNeeded = true, .isByLine = true, .line = wanted_, .start = {}, .length = kPieceBytes};
}

TextPiece ArrivingText::next() {
    const bool isWaitingForLine = std::ranges::any_of(asked_, &TextPiece::isByLine);
    if (asked_.size() == kPiecesAtOnce || isWaitingForLine || (!isSizeKnown_ && !asked_.empty())) {
        return {};
    }
    if (!isSizeKnown_) {
        return ask({.isNeeded = true, .isByLine = false, .line = {}, .start = {0}, .length = kPieceBytes});
    }
    const std::vector<ByteRange> needed = notAskedFor();
    if (const TextPiece piece = wantedPiece(needed); piece.isNeeded) {
        return ask(piece);
    }
    if (needed.empty()) {
        return {};
    }
    ByteRange range = needed.front();
    const auto later = std::ranges::find_if(needed, [&](const ByteRange& other) { return other.end > after_; });
    if (later != needed.end()) {
        range = {.start = std::max(later->start, after_), .end = later->end};
    }
    // Asking for more than there is at the end costs nothing.
    const std::int64_t length = range.end < text_.endOffset() ? std::min(range.length(), kPieceBytes) : kPieceBytes;
    after_ = range.start + length;
    return ask({.isNeeded = true, .isByLine = false, .line = {}, .start = range.start, .length = length});
}

bool ArrivingText::take(const TextPiece& asked, ByteOffset start, LineIndex line, std::int64_t size,
                        const Rope& piece) {
    const auto found = std::ranges::find_if(asked_, [&](const TextPiece& other) {
        return other.isByLine == asked.isByLine && other.line == asked.line && other.start == asked.start;
    });
    if (found != asked_.end()) {
        asked_.erase(found);
    }
    if (!isSizeKnown_) {
        isSizeKnown_ = true;
        text_ = Rope::missing(size, 0);
    }
    const bool isEmpty = piece.byteCount() == 0 && start < text_.endOffset();
    if (size != text_.byteCount() || isEmpty) {
        return false;
    }
    std::optional<Rope> filled = text_.filled(start, line, asked.isByLine, piece, knowsLines_);
    if (!filled) {
        return false;
    }
    text_ = std::move(*filled);
    if (asked.isByLine) {
        after_ = start + piece.byteCount();
    }
    return true;
}

} // namespace transom
