#pragma once

#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/Search.h"

#include <atomic>
#include <functional>
#include <map>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace re2 {
class RE2;
} // namespace re2

namespace transom {

// A query that's ready to be looked for. Any thread can use it.
class SearchPattern {
public:
    explicit SearchPattern(SearchQuery query);
    ~SearchPattern();
    SearchPattern(const SearchPattern&) = delete;
    SearchPattern& operator=(const SearchPattern&) = delete;
    SearchPattern(SearchPattern&&) = delete;
    SearchPattern& operator=(SearchPattern&&) = delete;

    [[nodiscard]] const SearchQuery& query() const { return query_; }
    // What's wrong with it, or nothing.
    [[nodiscard]] std::string problem() const;
    // Whether every match is inside one line, as far as can be told without looking.
    [[nodiscard]] bool staysInLine() const;

    // Calls `found` for each match inside a range, in order, until it returns false or `isStopped` is true. None is
    // empty, and none overlaps another.
    void eachMatch(const Rope& text, ByteRange within, const std::atomic<bool>* isStopped,
                   const std::function<bool(ByteRange)>& found) const;

    // What takes the place of a match.
    [[nodiscard]] std::string replacement(const Rope& text, ByteRange match, std::string_view with) const;

private:
    [[nodiscard]] std::string expanded(const std::vector<std::string_view>& groups, std::string_view with) const;

    SearchQuery query_;
    // Whether a line ends the same way in every file, since `$` only comes before a `\n`, and a dot would take a
    // `\r` for part of the line.
    bool isByLines_ = true;
    std::unique_ptr<re2::RE2> regex_;
    // How many the query itself has.
    int groups_ = 0;
    std::map<std::string, int> names_;
};

} // namespace transom
