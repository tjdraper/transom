#pragma once

#include "TransomCore/SwiftBridging.h"

#include <atomic>
#include <cstdint>
#include <memory>
#include <string>

namespace transom {
class SearchJob;
} // namespace transom

// Swift only finds these outside a namespace.
void transomRetainSearchJob(transom::SearchJob* job);
void transomReleaseSearchJob(transom::SearchJob* job);

namespace transom {

// What to find in a text, by the same rules as the runner's search of a project (`search/text` in the protocol).
struct SearchQuery {
    std::string text;
    bool matchesCase = false;
    bool isWholeWords = false;
    // One of RE2's regular expressions, where `^` and `$` stand for the ends of a line.
    bool isRegex = false;
    friend bool operator==(const SearchQuery& left, const SearchQuery& right) {
        return left.text == right.text && left.matchesCase == right.matchesCase &&
               left.isWholeWords == right.isWholeWords && left.isRegex == right.isRegex;
    }
};

// Looking through a whole text. `run` can be called on any thread while the document keeps changing.
class TRANSOM_SHARED_REFERENCE(transomRetainSearchJob, transomReleaseSearchJob) SearchJob {
public:
    SearchJob(const SearchJob&) = delete;
    SearchJob& operator=(const SearchJob&) = delete;
    SearchJob(SearchJob&&) = delete;
    SearchJob& operator=(SearchJob&&) = delete;

    void run();
    // Makes `run` end early, from any thread, once nobody wants what it would find.
    void stop() { isStopped_ = true; }

private:
    friend class MatchList;
    friend void ::transomRetainSearchJob(SearchJob* job);
    friend void ::transomReleaseSearchJob(SearchJob* job);

    struct Work;
    explicit SearchJob(std::unique_ptr<Work> work);
    ~SearchJob();

    std::unique_ptr<Work> work_;
    std::atomic<bool> isStopped_ = false;
    std::atomic<int> references_{1};
};

} // namespace transom
