#include "TransomCore/ParseJob.h"

#include "Highlighter.h"

#include <cstdint>
#include <optional>
#include <utility>

namespace transom {

struct ParseJob::Work {
    std::uint64_t owner;
    Rope text;
    SyntaxTree tree;
};

ParseJob::ParseJob(std::uint64_t owner, const Rope& text, const SyntaxTree& tree)
    : work_(std::make_unique<Work>(Work{.owner = owner, .text = text, .tree = tree})) {}

ParseJob::~ParseJob() = default;

void ParseJob::run() {
    work_->tree.update(work_->text, std::nullopt);
}

void Highlighter::finishJob(ParseJob& job) {
    if (job.work_->owner != id_ || !isJobRunning_) {
        return;
    }
    isJobRunning_ = false;
    needsJob_ = false;
    hasStyles_ = true;
    tree_ = std::move(job.work_->tree);
    for (const Edited& edited : std::exchange(editsDuringJob_, {})) {
        tree_.edit(edited.before, edited.after, edited.edit);
    }
    // Few enough are kept that finding out which ones changed isn't worth it.
    kept_.clear();
}

} // namespace transom

void transomRetainParseJob(transom::ParseJob* job) {
    job->references_.fetch_add(1, std::memory_order_relaxed);
}

void transomReleaseParseJob(transom::ParseJob* job) {
    if (job->references_.fetch_sub(1, std::memory_order_acq_rel) == 1) {
        delete job;
    }
}
