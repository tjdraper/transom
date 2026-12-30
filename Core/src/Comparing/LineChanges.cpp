#include "LineChanges.h"

#include "LineComparison.h"

#include <algorithm>
#include <atomic>
#include <iterator>
#include <utility>

namespace transom {

struct CompareJob::Work {
    std::uint64_t comparison = 0;
    Rope before;
    Rope text;
    std::vector<LineChange> found;
};

CompareJob::CompareJob(std::unique_ptr<Work> work) : work_(std::move(work)) {}
CompareJob::~CompareJob() = default;

void CompareJob::run() {
    const auto all = [](const Rope& text) { return LineRange{.first = {0}, .end = {endedLineCount(text)}}; };
    work_->found = compareLines(work_->before, all(work_->before), work_->text, all(work_->text));
}

std::uint64_t LineChanges::nextId() {
    static std::atomic<std::uint64_t> next = 0;
    return next++;
}

void LineChanges::compareWith(const Rope& before) {
    // What there is stays until it's been compared again, so the marks don't go away for a moment. It's still about
    // the text before, which has to stay with it.
    next_ = before;
    if (!isComparing_) {
        before_ = before;
    }
    isComparing_ = true;
    comparison_ = nextId();
    isJobRunning_ = false;
    needsJob_ = true;
    swapsDuringJob_.clear();
}

void LineChanges::stop() {
    *this = {};
}

void LineChanges::textChanged(const Rope& previous, const Rope& text, const ChangedLines& lines) {
    if (!isComparing_) {
        return;
    }
    const auto end = [&](const Rope& whole, std::int64_t newlines) {
        return LineIndex{std::min(lines.first.value + newlines + 1, endedLineCount(whole))};
    };
    const Swap swap{.first = lines.first,
                    .end = std::max(end(previous, lines.removedNewlines), lines.first),
                    .newEnd = std::max(end(text, lines.insertedNewlines), lines.first)};
    if (isJobRunning_) {
        swapsDuringJob_.push_back(swap);
    }
    apply(swap);
}

void LineChanges::apply(const Swap& swap) {
    const auto first =
        std::ranges::partition_point(changes_, [&](const Kept& kept) { return kept.change.lines.end < swap.first; });
    const auto last = std::partition_point(first, changes_.end(),
                                           [&](const Kept& kept) { return kept.change.lines.first <= swap.end; });
    // How many lines further on the lines after a change are in the text before.
    const auto shiftAfter = [&](std::vector<Kept>::const_iterator next) {
        return next == changes_.cbegin() ? 0 : std::prev(next)->change.before.end - std::prev(next)->change.lines.end;
    };
    LineRange lines{.first = swap.first, .end = swap.end};
    if (first != last) {
        lines.first = std::min(lines.first, first->change.lines.first);
        lines.end = std::max(lines.end, std::prev(last)->change.lines.end);
    }
    const LineRange before{.first = lines.first + shiftAfter(first), .end = lines.end + shiftAfter(last)};
    const std::int64_t added = swap.newEnd - swap.end;
    for (auto after = last; after != changes_.end(); ++after) {
        LineRange& moved = after->change.lines;
        moved = {.first = moved.first + added, .end = moved.end + added};
    }
    lines.end = lines.end + added;
    const Kept merged{.change = {.lines = lines, .before = before}, .isRough = true};
    if (first == last) {
        changes_.insert(first, merged);
    } else {
        *first = merged;
        changes_.erase(std::next(first), last);
    }
    hasRough_ = true;
}

void LineChanges::settle(const Rope& text) {
    // Past this, a job on another thread is better than making whoever is typing wait.
    constexpr std::int64_t kLargest = std::int64_t{128} * 1024;
    if (!hasRough_) {
        return;
    }
    hasRough_ = false;
    std::int64_t compared = 0;
    std::vector<Kept> settled;
    settled.reserve(changes_.size());
    for (const Kept& kept : changes_) {
        if (!kept.isRough) {
            settled.push_back(kept);
            continue;
        }
        const LineRange& lines = kept.change.lines;
        const LineRange& before = kept.change.before;
        const bool isOneSided = lines.first == lines.end || before.first == before.end;
        if (!isOneSided) {
            compared += bytesOf(text, lines).length() + bytesOf(before_, before).length();
        }
        if (!isOneSided && compared > kLargest) {
            settled.push_back(kept);
            hasRough_ = true;
            needsJob_ = true;
            continue;
        }
        for (const LineChange& change : compareLines(before_, before, text, lines)) {
            settled.push_back({.change = change});
        }
    }
    changes_ = std::move(settled);
}

CompareJob* LineChanges::startJob(const Rope& text) {
    isJobRunning_ = true;
    needsJob_ = false;
    swapsDuringJob_.clear();
    return new CompareJob(std::make_unique<CompareJob::Work>(
        CompareJob::Work{.comparison = comparison_, .before = next_, .text = text, .found = {}}));
}

void LineChanges::finishJob(CompareJob& job, const Rope& text) {
    if (job.work_->comparison != comparison_ || !isJobRunning_) {
        return;
    }
    isJobRunning_ = false;
    needsJob_ = false;
    before_ = next_;
    changes_.clear();
    changes_.reserve(job.work_->found.size());
    for (const LineChange& change : job.work_->found) {
        changes_.push_back({.change = change});
    }
    hasRough_ = false;
    for (const Swap& swap : std::exchange(swapsDuringJob_, {})) {
        apply(swap);
    }
    settle(text);
}

std::int64_t LineChanges::count() const {
    return std::ssize(changes_);
}

LineChange LineChanges::at(std::int64_t index) const {
    return changes_[static_cast<std::size_t>(index)].change;
}

std::int64_t LineChanges::firstReaching(LineIndex line) const {
    const auto found = std::ranges::partition_point(changes_, [&](const Kept& kept) {
        return std::max(kept.change.lines.end, kept.change.lines.first + 1) <= line;
    });
    return found - changes_.begin();
}

} // namespace transom

void transomRetainCompareJob(transom::CompareJob* job) {
    job->references_.fetch_add(1, std::memory_order_relaxed);
}

void transomReleaseCompareJob(transom::CompareJob* job) {
    if (job->references_.fetch_sub(1, std::memory_order_acq_rel) == 1) {
        delete job;
    }
}
