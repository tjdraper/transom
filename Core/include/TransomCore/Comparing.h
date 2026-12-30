#pragma once

#include "TransomCore/Positions.h"
#include "TransomCore/SwiftBridging.h"

#include <atomic>
#include <cstdint>
#include <memory>

namespace transom {
class CompareJob;
} // namespace transom

// Swift only finds these outside a namespace.
void transomRetainCompareJob(transom::CompareJob* job);
void transomReleaseCompareJob(transom::CompareJob* job);

namespace transom {

enum class LineChangeKind : std::uint8_t { Added, Modified, Removed };

// Lines that differ from another text's. Text that ends with a newline has no line after it here, and whether the
// last line has one doesn't count.
struct LineChange {
    // Empty when lines were removed, and then it's where they were.
    LineRange lines;
    // Those in the other text, which are none when lines were added.
    LineRange before;

    [[nodiscard]] LineChangeKind kind() const {
        if (before.first == before.end) {
            return LineChangeKind::Added;
        }
        return lines.first == lines.end ? LineChangeKind::Removed : LineChangeKind::Modified;
    }
    friend bool operator==(const LineChange& left, const LineChange& right) {
        return left.lines.first == right.lines.first && left.lines.end == right.lines.end &&
               left.before.first == right.before.first && left.before.end == right.before.end;
    }
};

// Comparing two whole texts. `run` can be called on any thread while the document keeps changing.
class TRANSOM_SHARED_REFERENCE(transomRetainCompareJob, transomReleaseCompareJob) CompareJob {
public:
    CompareJob(const CompareJob&) = delete;
    CompareJob& operator=(const CompareJob&) = delete;
    CompareJob(CompareJob&&) = delete;
    CompareJob& operator=(CompareJob&&) = delete;

    void run();

private:
    friend class LineChanges;
    friend void ::transomRetainCompareJob(CompareJob* job);
    friend void ::transomReleaseCompareJob(CompareJob* job);

    struct Work;
    explicit CompareJob(std::unique_ptr<Work> work);
    ~CompareJob();

    std::unique_ptr<Work> work_;
    std::atomic<int> references_{1};
};

} // namespace transom
