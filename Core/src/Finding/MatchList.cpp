#include "MatchList.h"

#include <algorithm>
#include <atomic>

namespace transom {

struct SearchJob::Work {
    std::uint64_t search = 0;
    Rope text;
    std::shared_ptr<const SearchPattern> pattern;
    std::vector<ByteRange> ranges;
    std::vector<ByteRange> found;
    bool hasMore = false;
    bool isDone = false;
};

namespace {

ByteOffset moved(ByteOffset offset, ByteRange removed, std::int64_t inserted) {
    if (offset < removed.end) {
        return offset <= removed.start ? offset : removed.start + std::min(offset - removed.start, inserted);
    }
    return removed.isEmpty() && offset == removed.start ? offset : offset + (inserted - removed.length());
}

} // namespace

SearchJob::SearchJob(std::unique_ptr<Work> work) : work_(std::move(work)) {}
SearchJob::~SearchJob() = default;

void SearchJob::run() {
    for (const ByteRange& range : work_->ranges) {
        work_->pattern->eachMatch(work_->text, range, &isStopped_, [&](ByteRange match) {
            work_->hasMore = work_->found.size() >= MatchList::kMostKept;
            if (!work_->hasMore) {
                work_->found.push_back(match);
            }
            return !work_->hasMore;
        });
    }
    work_->isDone = !isStopped_;
}

std::uint64_t MatchList::nextId() {
    static std::atomic<std::uint64_t> next = 0;
    return next++;
}

bool MatchList::isSearching() const {
    return pattern_ != nullptr && pattern_->problem().empty();
}

void MatchList::search(const SearchQuery& query) {
    if (pattern_ != nullptr && pattern_->query() == query) {
        return;
    }
    pattern_ = query.text.empty() ? nullptr : std::make_shared<const SearchPattern>(query);
    startOver();
}

void MatchList::limit(std::optional<std::vector<ByteRange>> ranges) {
    limits_ = std::move(ranges);
    startOver();
}

void MatchList::startOver() {
    changes_.clear();
    matches_.clear();
    hasMore_ = false;
    search_ = nextId();
    isJobRunning_ = false;
    needsJob_ = isSearching();
}

void MatchList::textChanged(ByteRange removed, std::int64_t inserted) {
    if (limits_) {
        for (ByteRange& range : *limits_) {
            range = {.start = moved(range.start, removed, inserted), .end = moved(range.end, removed, inserted)};
        }
    }
    if (isSearching()) {
        changes_.push_back({.removed = removed, .inserted = inserted});
    }
}

void MatchList::settle(const Rope& text) {
    // Past these, a job on another thread is better than making whoever is typing wait.
    constexpr std::size_t kMostChanges = 64;
    constexpr std::int64_t kLongest = std::int64_t{64} * 1024;
    const std::vector<Changed> changes = std::exchange(changes_, {});
    if (changes.empty()) {
        return;
    }
    if (changes.size() > kMostChanges) {
        matches_.clear();
        needsJob_ = true;
        return;
    }
    std::vector<ByteRange> dirty;
    for (const Changed& change : changes) {
        const std::int64_t added = change.inserted - change.removed.length();
        const auto first = std::ranges::upper_bound(matches_, change.removed.start, {}, &ByteRange::end);
        auto last = first;
        while (last != matches_.end() && last->start < change.removed.end) {
            ++last;
        }
        for (auto after = last; after != matches_.end(); ++after) {
            *after = {.start = after->start + added, .end = after->end + added};
        }
        matches_.erase(first, last);
        for (ByteRange& range : dirty) {
            range = {.start = moved(range.start, change.removed, change.inserted),
                     .end = moved(range.end, change.removed, change.inserted)};
        }
        dirty.push_back({.start = change.removed.start, .end = change.removed.start + change.inserted});
    }
    if (needsJob_ || isJobRunning_ || hasMore_ || !pattern_->staysInLine()) {
        needsJob_ = true;
        return;
    }
    for (const ByteRange& range : dirty) {
        const ByteRange lines{.start = text.lineStart(text.line(range.start)),
                              .end = text.lineEnd(text.line(range.end))};
        if (lines.length() > kLongest) {
            needsJob_ = true;
            return;
        }
        std::vector<ByteRange> found;
        for (const ByteRange& limit : limits_.value_or(std::vector<ByteRange>{lines})) {
            const ByteRange both{.start = std::max(limit.start, lines.start), .end = std::min(limit.end, lines.end)};
            pattern_->eachMatch(text, both, nullptr, [&](ByteRange match) {
                found.push_back(match);
                return true;
            });
        }
        const auto first = std::ranges::upper_bound(matches_, lines.start, {}, &ByteRange::end);
        const auto last = std::ranges::lower_bound(matches_, lines.end, {}, &ByteRange::start);
        const auto place = matches_.erase(first, std::max(first, last));
        matches_.insert(place, found.begin(), found.end());
    }
}

SearchJob* MatchList::startJob(const Rope& text) {
    isJobRunning_ = true;
    needsJob_ = false;
    const std::vector<ByteRange> everything{{.start = {0}, .end = text.endOffset()}};
    return new SearchJob(std::make_unique<SearchJob::Work>(SearchJob::Work{.search = search_,
                                                                           .text = text,
                                                                           .pattern = pattern_,
                                                                           .ranges = limits_.value_or(everything),
                                                                           .found = {},
                                                                           .hasMore = false,
                                                                           .isDone = false}));
}

void MatchList::finishJob(SearchJob& job, const Rope& text) {
    if (job.work_->search != search_ || !isJobRunning_) {
        return;
    }
    isJobRunning_ = false;
    // What was typed meanwhile moved the matches there were, which are closer than what it found.
    if (!job.work_->isDone || needsJob_ || !job.work_->text.isSameTree(text)) {
        needsJob_ = true;
        return;
    }
    matches_ = std::move(job.work_->found);
    hasMore_ = job.work_->hasMore;
}

} // namespace transom

void transomRetainSearchJob(transom::SearchJob* job) {
    job->references_.fetch_add(1, std::memory_order_relaxed);
}

void transomReleaseSearchJob(transom::SearchJob* job) {
    if (job->references_.fetch_sub(1, std::memory_order_acq_rel) == 1) {
        delete job;
    }
}
