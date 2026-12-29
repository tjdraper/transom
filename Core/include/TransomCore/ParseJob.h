#pragma once

#include "TransomCore/SwiftBridging.h"

#include <atomic>
#include <cstdint>
#include <memory>

namespace transom {
class ParseJob;
class SyntaxTree;
class Rope;
} // namespace transom

// Swift only finds these outside a namespace.
void transomRetainParseJob(transom::ParseJob* job);
void transomReleaseParseJob(transom::ParseJob* job);

namespace transom {

// Parsing that takes too long to do between two frames. `run` can be called on any thread while the document
// keeps changing.
class TRANSOM_SHARED_REFERENCE(transomRetainParseJob, transomReleaseParseJob) ParseJob {
public:
    ParseJob(const ParseJob&) = delete;
    ParseJob& operator=(const ParseJob&) = delete;
    ParseJob(ParseJob&&) = delete;
    ParseJob& operator=(ParseJob&&) = delete;

    void run();

private:
    friend class Highlighter;
    friend void ::transomRetainParseJob(ParseJob* job);
    friend void ::transomReleaseParseJob(ParseJob* job);

    ParseJob(std::uint64_t owner, const Rope& text, const SyntaxTree& tree);
    ~ParseJob();

    struct Work;
    std::unique_ptr<Work> work_;
    std::atomic<int> references_{1};
};

} // namespace transom
