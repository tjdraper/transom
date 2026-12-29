#include "Highlighter.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <utility>

namespace transom {

namespace {

// Of the 8 milliseconds between two frames at 120 Hz.
constexpr std::chrono::milliseconds kParseBudget{2};

// Coloring a line this long takes longer than a frame, and nobody reads one.
constexpr std::int64_t kLongestStyledLine = std::int64_t{32} * 1024;

} // namespace

std::uint64_t Highlighter::nextId() {
    static std::atomic<std::uint64_t> next = 0;
    return next++;
}

void Highlighter::edit(const Rope& before, const Rope& after, const TextEdit& edit) {
    tree_.edit(before, after, edit);
    if (isJobRunning_) {
        editsDuringJob_.push_back({.before = before, .after = after, .edit = edit});
    }
    const LineIndex first = before.line(edit.removed.start);
    const std::int64_t removed = before.line(edit.removed.end).value - first.value;
    const std::int64_t inserted = after.line(edit.removed.start + edit.inserted).value - first.value;
    const std::int64_t slot = first.value - keptFirst_.value;
    if (slot < 0) {
        if (first.value + removed >= keptFirst_.value) {
            kept_.clear();
        } else {
            keptFirst_ = keptFirst_ + (inserted - removed);
        }
        return;
    }
    if (std::cmp_greater_equal(slot, kept_.size())) {
        return;
    }
    const auto from = kept_.begin() + slot;
    const auto until = kept_.begin() + std::min<std::int64_t>(slot + removed + 1, std::ssize(kept_));
    const auto next = kept_.erase(from, until);
    kept_.insert(next, static_cast<std::size_t>(inserted) + 1, std::nullopt);
}

void Highlighter::prepare(const Rope& text, LineIndex first, LineIndex end) {
    if (!isJobRunning_ && !needsJob_ && !tree_.isCurrent()) {
        needsJob_ = !tree_.update(text, std::chrono::steady_clock::now() + kParseBudget);
        hasStyles_ = hasStyles_ || !needsJob_;
        forgetChanged(text);
    }
    if (!hasStyles_) {
        return;
    }
    constexpr std::int64_t kMargin = 32;
    constexpr std::size_t kMostKept = 1024;
    const LineIndex keptEnd = keptFirst_ + std::ssize(kept_);
    if (kept_.empty() || kept_.size() > kMostKept || first > keptEnd || end < keptFirst_) {
        keptFirst_ = first;
        kept_.clear();
    }
    if (first < keptFirst_) {
        kept_.insert(kept_.begin(), static_cast<std::size_t>(keptFirst_.value - first.value), std::nullopt);
        keptFirst_ = first;
    }
    for (LineIndex line = first; line < end;) {
        const auto slot = static_cast<std::size_t>(line.value - keptFirst_.value);
        if (slot < kept_.size() && kept_[slot]) {
            line = line + 1;
            continue;
        }
        // Lines scroll into view one at a time, and reading a few more costs little.
        LineIndex until = std::min(line + kMargin, LineIndex{text.lineCount()});
        for (LineIndex next = line + 1; next < until; next = next + 1) {
            const auto nextSlot = static_cast<std::size_t>(next.value - keptFirst_.value);
            if (nextSlot < kept_.size() && kept_[nextSlot]) {
                until = next;
            }
        }
        until = std::max(until, line + 1);
        std::vector<LineStyles> lines = read(text, line, until);
        kept_.resize(std::max(kept_.size(), slot + lines.size()));
        std::ranges::move(lines, kept_.begin() + static_cast<std::ptrdiff_t>(slot));
        line = until;
    }
}

const LineStyles& Highlighter::line(LineIndex line) const {
    static const LineStyles kNone;
    const std::int64_t slot = line.value - keptFirst_.value;
    if (slot < 0 || std::cmp_greater_equal(slot, kept_.size())) {
        return kNone;
    }
    const std::optional<LineStyles>& styles = kept_[static_cast<std::size_t>(slot)];
    return styles ? *styles : kNone;
}

void Highlighter::forgetChanged(const Rope& text) {
    for (const ByteRange& range : tree_.takeChanged()) {
        forget(text.line(range.start), text.line(range.end) + 1);
    }
}

void Highlighter::forget(LineIndex first, LineIndex end) {
    const std::int64_t from = std::max<std::int64_t>(first.value - keptFirst_.value, 0);
    const std::int64_t until = std::min<std::int64_t>(end.value - keptFirst_.value, std::ssize(kept_));
    for (std::int64_t slot = from; slot < until; ++slot) {
        kept_[static_cast<std::size_t>(slot)].reset();
    }
}

std::vector<LineStyles> Highlighter::read(const Rope& text, LineIndex first, LineIndex end) const {
    std::vector<LineStyles> lines(static_cast<std::size_t>(end.value - first.value));
    const auto readRun = [&](LineIndex from, LineIndex until) {
        if (from == until) {
            return;
        }
        const ByteRange range{.start = text.lineStart(from), .end = text.lineEnd(until - 1)};
        const std::vector<StyleId> styles = tree_.styles(text, range);
        for (LineIndex line = from; line < until; line = line + 1) {
            const std::int64_t start = text.lineStart(line) - range.start;
            const auto lineBegin = styles.begin() + start;
            const auto lineEnd = lineBegin + (text.lineEnd(line) - text.lineStart(line));
            for (auto run = lineBegin; run != lineEnd;) {
                const StyleId style = *run;
                const auto runEnd = std::find_if(run, lineEnd, [&](StyleId other) { return other != style; });
                if (style != StyleId::Plain) {
                    lines[static_cast<std::size_t>(line.value - first.value)].push_back(
                        {.start = static_cast<std::int32_t>(run - lineBegin),
                         .length = static_cast<std::int32_t>(runEnd - run),
                         .style = style});
                }
                run = runEnd;
            }
        }
    };
    LineIndex runStart = first;
    for (LineIndex line = first; line < end; line = line + 1) {
        if (text.lineEnd(line) - text.lineStart(line) > kLongestStyledLine) {
            readRun(runStart, line);
            runStart = line + 1;
        }
    }
    readRun(runStart, end);
    return lines;
}

std::vector<Fold> Highlighter::folds(const Rope& text, LineIndex first, LineIndex end) const {
    return tree_.folds(text, {.start = text.lineStart(first), .end = text.lineEnd(end - 1) + 1});
}

ParseJob* Highlighter::startJob(const Rope& text) {
    isJobRunning_ = true;
    editsDuringJob_.clear();
    return new ParseJob(id_, text, tree_);
}

} // namespace transom
