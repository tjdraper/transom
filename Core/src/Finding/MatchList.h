#pragma once

#include "SearchPattern.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/Search.h"

#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace transom {

// What a view's search has found, kept with its text as that changes.
class MatchList {
public:
    // Any more are counted as only "more", since a list of them all could take more memory than the text.
    static constexpr std::size_t kMostKept = 1'000'000;

    void search(const SearchQuery& query);
    [[nodiscard]] const SearchPattern* pattern() const { return pattern_.get(); }
    // Only what's inside these from now on, or everything.
    void limit(std::optional<std::vector<ByteRange>> ranges);
    [[nodiscard]] const std::optional<std::vector<ByteRange>>& limits() const { return limits_; }

    void startOver();
    void textArrived() { needsJob_ = isSearching(); }
    void textChanged(ByteRange removed, std::int64_t inserted);
    // After the last of several changes. Looks again at the lines they were in, when that's quick.
    void settle(const Rope& text);

    [[nodiscard]] bool needsJob() const { return needsJob_ && !isJobRunning_; }
    SearchJob* startJob(const Rope& text);
    void finishJob(SearchJob& job, const Rope& text);

    [[nodiscard]] const std::vector<ByteRange>& matches() const { return matches_; }
    [[nodiscard]] bool hasMore() const { return hasMore_; }

private:
    [[nodiscard]] bool isSearching() const;
    static std::uint64_t nextId();

    std::shared_ptr<const SearchPattern> pattern_;
    std::optional<std::vector<ByteRange>> limits_;
    std::vector<ByteRange> matches_;
    bool hasMore_ = false;
    bool needsJob_ = false;
    bool isJobRunning_ = false;
    // Tells a job for this search from those before it.
    std::uint64_t search_ = 0;
    struct Changed {
        ByteRange removed;
        std::int64_t inserted = 0;
    };
    std::vector<Changed> changes_;
};

} // namespace transom
