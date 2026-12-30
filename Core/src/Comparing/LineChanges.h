#pragma once

#include "TransomCore/Comparing.h"
#include "TransomCore/FoldedLines.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"

#include <cstdint>
#include <vector>

namespace transom {

// The lines of a text that differ from another one, kept right as the text is edited. Between any two changes, the
// lines of both texts are always the same. What's edited is compared again there and then when it's small, and is one
// rough change until a job has compared everything when it isn't.
class LineChanges {
public:
    void compareWith(const Rope& before);
    void stop();
    [[nodiscard]] bool isComparing() const { return isComparing_; }
    [[nodiscard]] const Rope& before() const { return before_; }

    void textChanged(const Rope& previous, const Rope& text, const ChangedLines& lines);
    // After the last of several changes.
    void settle(const Rope& text);

    [[nodiscard]] bool needsJob() const { return needsJob_ && !isJobRunning_; }
    CompareJob* startJob(const Rope& text);
    void finishJob(CompareJob& job, const Rope& text);

    [[nodiscard]] std::int64_t count() const;
    [[nodiscard]] LineChange at(std::int64_t index) const;
    // The first one that ends after a line or removed lines there, or `count`.
    [[nodiscard]] std::int64_t firstReaching(LineIndex line) const;

private:
    // Some lines that others took the place of, which start at the same one.
    struct Swap {
        LineIndex first;
        LineIndex end;
        LineIndex newEnd;
    };
    struct Kept {
        LineChange change;
        // Whether some of its lines may be the same after all.
        bool isRough = false;
    };

    static std::uint64_t nextId();
    void apply(const Swap& swap);

    bool isComparing_ = false;
    // What the changes are about, and what they will be once a job has compared it.
    Rope before_;
    Rope next_;
    std::vector<Kept> changes_;
    bool hasRough_ = false;
    bool needsJob_ = false;
    bool isJobRunning_ = false;
    // Tells a job for this comparison from those before it.
    std::uint64_t comparison_ = 0;
    std::vector<Swap> swapsDuringJob_;
};

} // namespace transom
