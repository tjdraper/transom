#include "LineComparison.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <utility>

namespace transom {

namespace {

// Bounds the time and memory a comparison takes. Past it, the lines in question count as replaced, which is still
// right, and only less exact.
constexpr std::int32_t kMostSearches = 1000;

// A line that the text before doesn't have.
constexpr std::int32_t kUnknown = -1;

std::int64_t sameLinesAtStart(const Rope& one, const Rope& other) {
    const std::int64_t same = Rope::sameStart(one, other);
    if (same == one.byteCount() && same == other.byteCount()) {
        return endedLineCount(one);
    }
    const LineIndex line = one.line({same});
    // One text can end where the other has only the line's newline.
    const auto isLast = [&](const Rope& text) { return same == text.byteCount() && text.lineStart(line).value < same; };
    const auto isEnded = [&](const Rope& text) {
        const std::string next = text.slice({.start = {same}, .end = {std::min(same + 2, text.byteCount())}}).string();
        return next.starts_with('\n') || next == "\r\n";
    };
    const bool isSameLine = (isLast(one) && isEnded(other)) || (isLast(other) && isEnded(one));
    return line.value + (isSameLine ? 1 : 0);
}

std::int64_t sameLinesAtEnd(const Rope& one, const Rope& other) {
    const std::int64_t same = Rope::sameEnd(one, other);
    const ByteOffset start = one.endOffset() - same;
    const ByteOffset otherStart = other.endOffset() - same;
    const auto isLineStart = [](const Rope& text, ByteOffset offset) {
        return text.lineStart(text.line(offset)) == offset;
    };
    const std::int64_t line = one.line(start).value;
    // Otherwise the first of them is the rest of a line whose start differs.
    const bool isWhole = isLineStart(one, start) && isLineStart(other, otherStart);
    return std::max<std::int64_t>(endedLineCount(one) - (isWhole ? line : line + 1), 0);
}

// Gives each line of the text before a number, and the lines of the text after the numbers of those they're the
// same as.
class LineNumbers {
public:
    explicit LineNumbers(std::string before) : before_(std::move(before)) {
        const std::string_view text = before_;
        for (std::size_t start = 0; start < text.size();) {
            const std::size_t newline = text.find('\n', start);
            const std::size_t end = newline == std::string_view::npos ? text.size() : newline + 1;
            const std::string_view line = text.substr(start, end - start);
            lines_.push_back(newline == std::string_view::npos ? addLast(line) : add(line));
            start = end;
        }
    }
    LineNumbers(const LineNumbers&) = delete;
    LineNumbers& operator=(const LineNumbers&) = delete;
    LineNumbers(LineNumbers&&) = delete;
    LineNumbers& operator=(LineNumbers&&) = delete;
    ~LineNumbers() = default;

    [[nodiscard]] const std::vector<std::int32_t>& lines() const { return lines_; }
    [[nodiscard]] std::size_t count() const { return numbers_.size(); }

    [[nodiscard]] std::vector<std::int32_t> linesOf(const Rope& text) const {
        std::vector<std::int32_t> lines;
        std::string begun;
        bool isBegun = false;
        const auto begin = [&](std::string_view part) {
            isBegun = true;
            // One that's longer than any before can't be the same, and may be too long to copy.
            if (begun.size() <= longest_) {
                begun += part.substr(0, longest_ + 1);
            }
        };
        for (ByteOffset offset{0}; offset < text.endOffset();) {
            const std::string_view chunk = text.chunk(offset).text;
            std::size_t start = 0;
            for (std::size_t newline = chunk.find('\n'); newline != std::string_view::npos;
                 newline = chunk.find('\n', start)) {
                const std::string_view part = chunk.substr(start, newline + 1 - start);
                if (isBegun) {
                    begin(part);
                }
                lines.push_back(numberOf(isBegun ? std::string_view(begun) : part));
                begun.clear();
                isBegun = false;
                start = newline + 1;
            }
            if (start < chunk.size()) {
                begin(chunk.substr(start));
            }
            offset = offset + static_cast<std::int64_t>(chunk.size());
        }
        if (isBegun) {
            lines.push_back(numberOfLast(begun));
        }
        return lines;
    }

private:
    std::int32_t add(std::string_view line) {
        longest_ = std::max(longest_, line.size());
        return numbers_.try_emplace(line, static_cast<std::int32_t>(numbers_.size())).first->second;
    }

    // One with no newline has the number of the same line with one. Only when there's none does either ending do, since
    // two lines that both have a newline, and different ones, aren't the same.
    std::int32_t addLast(std::string_view line) {
        withEndings_ = {std::string(line) + "\n", std::string(line) + "\r\n"};
        for (const std::string& ended : withEndings_) {
            if (const auto found = numbers_.find(ended); found != numbers_.end()) {
                const std::int32_t number = found->second;
                numbers_.emplace(line, number);
                longest_ = std::max(longest_, line.size());
                return number;
            }
        }
        const std::int32_t number = add(line);
        for (const std::string& ended : withEndings_) {
            numbers_.emplace(ended, number);
            longest_ = std::max(longest_, ended.size());
        }
        return number;
    }

    [[nodiscard]] std::int32_t numberOfLast(const std::string& line) const {
        for (const std::string_view ending : {"", "\n", "\r\n"}) {
            if (const std::int32_t number = numberOf(line + std::string(ending)); number != kUnknown) {
                return number;
            }
        }
        return kUnknown;
    }

    [[nodiscard]] std::int32_t numberOf(std::string_view line) const {
        const auto found = line.size() > longest_ ? numbers_.end() : numbers_.find(line);
        return found == numbers_.end() ? kUnknown : found->second;
    }

    std::string before_;
    std::vector<std::int32_t> lines_;
    // The last line as it would be with a newline, which `numbers_` can point into.
    std::array<std::string, 2> withEndings_;
    std::unordered_map<std::string_view, std::int32_t> numbers_;
    std::size_t longest_ = 0;
};

// Finds which lines of one list are which of another. Patience comes first, so that a function that was added isn't
// taken apart to match the braces of those around it.
class Matcher {
public:
    Matcher(const std::vector<std::int32_t>& from, const std::vector<std::int32_t>& until, std::size_t numbers)
        : from_(from), to_(until), seen_(numbers), matches_(from.size(), kUnknown) {}

    // The place in the second list of each in the first, or -1.
    std::vector<std::int32_t> matches() && {
        parts_.push_back({.from = 0, .fromEnd = std::ssize(from_), .start = 0, .end = std::ssize(to_)});
        while (!parts_.empty()) {
            const Part part = parts_.back();
            parts_.pop_back();
            match(part);
        }
        return std::move(matches_);
    }

private:
    struct Part {
        std::int64_t from = 0;
        std::int64_t fromEnd = 0;
        std::int64_t start = 0;
        std::int64_t end = 0;
    };
    struct Seen {
        bool isInFrom = false;
        bool isInTo = false;
        bool isRepeated = false;
        std::int64_t place = 0;
    };
    struct Pair {
        std::int64_t from = 0;
        std::int64_t place = 0;
        // The one before it in its run, or -1.
        std::int64_t previous = kUnknown;
    };

    [[nodiscard]] std::int32_t from(std::int64_t place) const { return from_[static_cast<std::size_t>(place)]; }
    [[nodiscard]] std::int32_t to(std::int64_t place) const { return to_[static_cast<std::size_t>(place)]; }
    [[nodiscard]] Seen& seen(std::int32_t number) { return seen_[static_cast<std::size_t>(number)]; }
    void take(std::int64_t place, std::int64_t match) {
        matches_[static_cast<std::size_t>(place)] = static_cast<std::int32_t>(match);
    }

    void match(Part part) {
        while (part.from < part.fromEnd && part.start < part.end && from(part.from) == to(part.start)) {
            take(part.from++, part.start++);
        }
        while (part.from < part.fromEnd && part.start < part.end && from(part.fromEnd - 1) == to(part.end - 1)) {
            take(--part.fromEnd, --part.end);
        }
        if (part.from == part.fromEnd || part.start == part.end) {
            return;
        }
        const std::vector<Pair> found = anchors(part);
        if (found.empty()) {
            search(part);
            return;
        }
        for (const Pair& anchor : found) {
            parts_.push_back({.from = part.from, .fromEnd = anchor.from, .start = part.start, .end = anchor.place});
            take(anchor.from, anchor.place);
            part.from = anchor.from + 1;
            part.start = anchor.place + 1;
        }
        parts_.push_back(part);
    }

    // The most lines that are in both parts once, and in the same order.
    std::vector<Pair> anchors(const Part& part) {
        for (std::int64_t place = part.start; place < part.end; ++place) {
            if (to(place) != kUnknown) {
                Seen& line = seen(to(place));
                line = {.isInFrom = false, .isInTo = true, .isRepeated = line.isInTo, .place = place};
            }
        }
        for (std::int64_t place = part.from; place < part.fromEnd; ++place) {
            Seen& line = seen(from(place));
            line.isRepeated = line.isRepeated || line.isInFrom;
            line.isInFrom = true;
        }
        // The longest rising run, by patience sorting.
        std::vector<Pair> pairs;
        std::vector<std::int64_t> piles;
        for (std::int64_t place = part.from; place < part.fromEnd; ++place) {
            const Seen& line = seen(from(place));
            if (!line.isInTo || line.isRepeated) {
                continue;
            }
            const auto pile = std::ranges::lower_bound(
                piles, line.place, {}, [&](std::int64_t top) { return pairs[static_cast<std::size_t>(top)].place; });
            pairs.push_back({.from = place,
                             .place = line.place,
                             .previous = pile == piles.begin() ? std::int64_t{kUnknown} : *std::prev(pile)});
            const std::int64_t added = std::ssize(pairs) - 1;
            if (pile == piles.end()) {
                piles.push_back(added);
            } else {
                *pile = added;
            }
        }
        std::vector<Pair> run;
        for (std::int64_t at = piles.empty() ? kUnknown : piles.back(); at != kUnknown;
             at = pairs[static_cast<std::size_t>(at)].previous) {
            run.push_back(pairs[static_cast<std::size_t>(at)]);
        }
        std::ranges::reverse(run);
        for (std::int64_t place = part.start; place < part.end; ++place) {
            if (to(place) != kUnknown) {
                seen(to(place)) = {};
            }
        }
        for (std::int64_t place = part.from; place < part.fromEnd; ++place) {
            seen(from(place)) = {};
        }
        return run;
    }

    // Myers' algorithm, which finds the fewest lines to add and remove.
    void search(const Part& part) {
        const std::int64_t width = part.fromEnd - part.from;
        const std::int64_t height = part.end - part.start;
        const std::int64_t most = std::min<std::int64_t>(width + height, kMostSearches);
        // How far into the first list the path on each diagonal has come.
        std::vector<std::int64_t> furthest(static_cast<std::size_t>((2 * most) + 3));
        const auto reached = [&](std::int64_t diagonal) -> std::int64_t& {
            return furthest[static_cast<std::size_t>(most + 1 + diagonal)];
        };
        // Those before each depth, of the diagonals it reads.
        std::vector<std::vector<std::int64_t>> trace;
        for (std::int64_t depth = 0; depth <= most; ++depth) {
            trace.emplace_back(furthest.begin() + (most - depth), furthest.begin() + (most + depth + 3));
            for (std::int64_t diagonal = -depth; diagonal <= depth; diagonal += 2) {
                const bool isDown =
                    diagonal == -depth || (diagonal != depth && reached(diagonal - 1) < reached(diagonal + 1));
                std::int64_t x = 0;
                if (depth > 0) {
                    x = isDown ? reached(diagonal + 1) : reached(diagonal - 1) + 1;
                }
                std::int64_t y = x - diagonal;
                while (x < width && y < height && from(part.from + x) == to(part.start + y)) {
                    ++x;
                    ++y;
                }
                reached(diagonal) = x;
                if (x >= width && y >= height) {
                    retrace(trace, part);
                    return;
                }
            }
        }
    }

    void retrace(const std::vector<std::vector<std::int64_t>>& trace, const Part& part) {
        std::int64_t x = part.fromEnd - part.from;
        std::int64_t y = part.end - part.start;
        for (std::int64_t depth = std::ssize(trace) - 1; depth > 0; --depth) {
            const auto reached = [&](std::int64_t diagonal) {
                return trace[static_cast<std::size_t>(depth)][static_cast<std::size_t>(depth + 1 + diagonal)];
            };
            const std::int64_t diagonal = x - y;
            const bool isDown =
                diagonal == -depth || (diagonal != depth && reached(diagonal - 1) < reached(diagonal + 1));
            const std::int64_t previous = isDown ? diagonal + 1 : diagonal - 1;
            const std::int64_t previousX = reached(previous);
            const std::int64_t previousY = previousX - previous;
            while (x > previousX && y > previousY) {
                take(part.from + --x, part.start + --y);
            }
            x = previousX;
            y = previousY;
        }
        while (x > 0 && y > 0) {
            take(part.from + --x, part.start + --y);
        }
    }

    const std::vector<std::int32_t>& from_;
    const std::vector<std::int32_t>& to_;
    // By a line's number. It's empty between uses.
    std::vector<Seen> seen_;
    std::vector<std::int32_t> matches_;
    // Still to be matched. A stack of its own, since a text can be made to nest these as deep as it's long.
    std::vector<Part> parts_;
};

} // namespace

std::int64_t endedLineCount(const Rope& text) {
    const std::int64_t newlines = text.metrics().newlines;
    return text.lineStart({newlines}) < text.endOffset() ? newlines + 1 : newlines;
}

ByteRange bytesOf(const Rope& text, LineRange lines) {
    const auto start = [&](LineIndex line) {
        return line.value > text.metrics().newlines ? text.endOffset() : text.lineStart(line);
    };
    return {.start = start(lines.first), .end = start(lines.end)};
}

ChangedBytes changedBytes(const Rope& before, const Rope& text, const LineChange& change) {
    ChangedBytes bytes{.now = bytesOf(text, change.lines), .before = bytesOf(before, change.before)};
    const auto follows = [](const Rope& whole, LineIndex line) {
        return line.value > 0 && line.value <= whole.metrics().newlines + 1;
    };
    if (!follows(text, change.lines.first) || !follows(before, change.before.first)) {
        return bytes;
    }
    const auto lineBefore = [](const Rope& whole, LineIndex first, ByteOffset end) {
        return end - whole.lineStart(first - 1);
    };
    const std::int64_t length = lineBefore(text, change.lines.first, bytes.now.start);
    const std::int64_t lengthBefore = lineBefore(before, change.before.first, bytes.before.start);
    const std::int64_t same = std::min(length, lengthBefore);
    bytes.now.start = bytes.now.start - (length - same);
    bytes.before.start = bytes.before.start - (lengthBefore - same);
    return bytes;
}

std::vector<LineChange> compareLines(const Rope& before, LineRange beforeLines, const Rope& after,
                                     LineRange afterLines) {
    const auto part = [](const Rope& text, LineRange lines) { return text.slice(bytesOf(text, lines)); };
    // Most changes are small, so little of a large text is left after this.
    const std::int64_t start = sameLinesAtStart(part(before, beforeLines), part(after, afterLines));
    beforeLines.first = beforeLines.first + start;
    afterLines.first = afterLines.first + start;
    const std::int64_t end = sameLinesAtEnd(part(before, beforeLines), part(after, afterLines));
    beforeLines.end = beforeLines.end - end;
    afterLines.end = afterLines.end - end;
    const std::int64_t removed = beforeLines.end - beforeLines.first;
    const std::int64_t added = afterLines.end - afterLines.first;
    if (removed == 0 && added == 0) {
        return {};
    }
    if (removed == 0 || added == 0) {
        return {{.lines = afterLines, .before = beforeLines}};
    }

    const LineNumbers numbers(part(before, beforeLines).string());
    const std::vector<std::int32_t> lines = numbers.linesOf(part(after, afterLines));
    const std::vector<std::int32_t> matches = Matcher(numbers.lines(), lines, numbers.count()).matches();
    std::vector<LineChange> changes;
    std::int64_t from = 0;
    std::int64_t place = 0;
    const auto changeUntil = [&](std::int64_t fromEnd, std::int64_t end) {
        if (from < fromEnd || place < end) {
            changes.push_back({.lines = {.first = afterLines.first + place, .end = afterLines.first + end},
                               .before = {.first = beforeLines.first + from, .end = beforeLines.first + fromEnd}});
        }
        from = fromEnd + 1;
        place = end + 1;
    };
    for (std::int64_t line = 0; line < removed; ++line) {
        if (const std::int32_t match = matches[static_cast<std::size_t>(line)]; match != kUnknown) {
            changeUntil(line, match);
        }
    }
    changeUntil(removed, added);
    return changes;
}

} // namespace transom
