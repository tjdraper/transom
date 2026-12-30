#include "Highlighter.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <iterator>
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
    const LineIndex last = before.line(edit.removed.end);
    const std::int64_t added = after.line(edit.removed.start + edit.inserted) - last;
    std::erase_if(kept_, [&](const KeptLine& line) { return first <= line.line && line.line <= last; });
    for (KeptLine& line : kept_) {
        if (line.line > last) {
            line.line = line.line + added;
        }
    }
}

void Highlighter::prepare(const Rope& text, std::span<const LineRange> shown) {
    if (!isJobRunning_ && !needsJob_ && !tree_.isCurrent()) {
        needsJob_ = !tree_.update(text, std::chrono::steady_clock::now() + kParseBudget);
        hasStyles_ = hasStyles_ || !needsJob_;
        forgetChanged(text);
    }
    if (!hasStyles_) {
        return;
    }
    // Lines scroll into view one at a time, and reading a few more costs little.
    constexpr std::int64_t kReadAhead = 32;
    constexpr std::size_t kMostKept = 1024;
    if (kept_.size() > kMostKept) {
        kept_.clear();
    }
    for (std::size_t index = 0; index < shown.size(); ++index) {
        const bool isLast = index + 1 == shown.size();
        // What comes after the others is folded.
        const LineIndex readable = isLast ? LineIndex{text.lineCount()} : shown[index].end;
        for (LineIndex line = shown[index].first; line < shown[index].end;) {
            const auto next = std::ranges::lower_bound(kept_, line, {}, &KeptLine::line);
            if (next != kept_.end() && next->line == line) {
                line = line + 1;
                continue;
            }
            LineIndex until = std::min(line + kReadAhead, readable);
            if (next != kept_.end()) {
                until = std::min(until, next->line);
            }
            until = std::max(until, line + 1);
            std::vector<KeptLine> found;
            for (LineStyles& styles : read(text, line, until)) {
                found.push_back({.line = line + std::ssize(found), .styles = std::move(styles)});
            }
            for (const Fold& fold : folds(text, line, until)) {
                found[static_cast<std::size_t>(fold.start - line)].startsFold = true;
            }
            kept_.insert(next, std::make_move_iterator(found.begin()), std::make_move_iterator(found.end()));
            line = until;
        }
    }
}

const Highlighter::KeptLine* Highlighter::kept(LineIndex line) const {
    const auto found = std::ranges::lower_bound(kept_, line, {}, &KeptLine::line);
    return found != kept_.end() && found->line == line ? &*found : nullptr;
}

const LineStyles& Highlighter::line(LineIndex line) const {
    static const LineStyles kNone;
    const KeptLine* found = kept(line);
    return found == nullptr ? kNone : found->styles;
}

bool Highlighter::startsFold(LineIndex line) const {
    const KeptLine* found = kept(line);
    return found != nullptr && found->startsFold;
}

void Highlighter::forgetChanged(const Rope& text) {
    for (const ByteRange& range : tree_.takeChanged()) {
        const LineIndex first = text.line(range.start);
        const LineIndex last = text.line(range.end);
        std::erase_if(kept_, [&](const KeptLine& line) { return first <= line.line && line.line <= last; });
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
