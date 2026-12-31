#include "MappedText.h"

#include <algorithm>
#include <iterator>

namespace transom::markdown {

void MappedText::append(std::string_view piece, std::int64_t source) {
    append({.text = piece,
            .source = {.start = {source}, .end = {source + static_cast<std::int64_t>(piece.size())}},
            .isVerbatim = true});
}

void MappedText::appendInstead(std::string_view piece, ByteRange source) {
    append({.text = piece, .source = source, .isVerbatim = false});
}

void MappedText::append(const Piece& piece) {
    if (piece.text.empty()) {
        return;
    }
    if (piece.isVerbatim && !runs_.empty() && runs_.back().isVerbatim &&
        runs_.back().source.end == piece.source.start) {
        runs_.back().source.end = piece.source.end;
    } else {
        runs_.push_back({.start = text_.size(), .source = piece.source, .isVerbatim = piece.isVerbatim});
    }
    text_ += piece.text;
}

void MappedText::cut(std::size_t size) {
    text_.resize(std::min(size, text_.size()));
    while (!runs_.empty() && runs_.back().start >= text_.size()) {
        runs_.pop_back();
    }
    if (!runs_.empty() && runs_.back().isVerbatim) {
        Run& last = runs_.back();
        last.source.end = last.source.start + static_cast<std::int64_t>(text_.size() - last.start);
    }
}

std::size_t MappedText::runAt(std::size_t offset) const {
    const auto after = std::ranges::upper_bound(runs_, offset, {}, &Run::start);
    return after == runs_.begin() ? 0 : static_cast<std::size_t>(std::distance(runs_.begin(), after)) - 1;
}

ByteRange MappedText::source(std::size_t start, std::size_t end) const {
    if (runs_.empty()) {
        return {};
    }
    const Run& first = runs_[runAt(start)];
    const ByteOffset from =
        first.source.start + (first.isVerbatim ? static_cast<std::int64_t>(start - first.start) : 0);
    if (end <= start) {
        return {.start = from, .end = from};
    }
    // What's after the last byte can be on another line.
    const Run& last = runs_[runAt(end - 1)];
    return {.start = from,
            .end = last.isVerbatim ? last.source.start + static_cast<std::int64_t>(end - last.start) : last.source.end};
}

MappedText MappedText::slice(std::size_t start, std::size_t end) const {
    MappedText result;
    for (const Piece& piece : pieces(start, end)) {
        result.append(piece);
    }
    return result;
}

std::vector<MappedText::Piece> MappedText::pieces(std::size_t start, std::size_t end) const {
    std::vector<Piece> result;
    for (std::size_t index = runAt(start); start < end && index < runs_.size(); ++index) {
        const Run& run = runs_[index];
        const std::size_t runEnd = index + 1 < runs_.size() ? runs_[index + 1].start : text_.size();
        const std::size_t pieceEnd = std::min(runEnd, end);
        result.push_back({.text = std::string_view(text_).substr(start, pieceEnd - start),
                          .source = source(start, pieceEnd),
                          .isVerbatim = run.isVerbatim});
        start = pieceEnd;
    }
    return result;
}

} // namespace transom::markdown
