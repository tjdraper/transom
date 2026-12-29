#pragma once

#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"

#include <tree_sitter/api.h>

#include <chrono>
#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <regex>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

using Deadline = std::optional<std::chrono::steady_clock::time_point>;

ByteRange rangeOf(TSNode node);

// A compiled Tree-sitter query, with the predicates that Tree-sitter leaves to its caller.
class Query {
public:
    Query(const TSLanguage* language, std::string_view source);

    // What's wrong with the source, or empty. A query with a problem matches nothing.
    [[nodiscard]] const std::string& problem() const { return problem_; }
    [[nodiscard]] bool isEmpty() const { return !query_ || ts_query_pattern_count(query_.get()) == 0; }
    [[nodiscard]] std::vector<std::string> captureNames() const;
    [[nodiscard]] std::optional<std::uint32_t> capture(std::string_view name) const;
    // What `#set!` gives a pattern, or nothing.
    [[nodiscard]] const std::string* setting(std::uint32_t pattern, std::string_view name) const;

    using Visit = std::function<void(const TSQueryMatch&)>;
    // Each match in `range` whose predicates hold. Returns false when it ran out of time.
    [[nodiscard]] bool eachMatch(TSNode node, const Rope& text, ByteRange range, const Deadline& deadline,
                                 const Visit& visit) const;

private:
    struct Predicate {
        enum class Kind : std::uint8_t { AnyOf, AnyOfIgnoringCase, Matches };
        Kind kind = Kind::AnyOf;
        bool isNegated = false;
        std::uint32_t capture = 0;
        std::vector<std::string> values;
        std::regex pattern;
        [[nodiscard]] bool accepts(const std::string& text) const;
    };
    struct Setting {
        std::string name;
        std::string value;
    };
    struct Pattern {
        std::vector<Predicate> predicates;
        std::vector<Setting> settings;
    };
    struct Deleter {
        void operator()(TSQuery* query) const { ts_query_delete(query); }
    };

    [[nodiscard]] std::string stringValue(std::uint32_t id) const;
    void readPattern(std::uint32_t index);
    void addPredicate(Pattern& pattern, const std::vector<TSQueryPredicateStep>& steps);
    [[nodiscard]] bool accepts(const TSQueryMatch& match, const Rope& text) const;

    std::unique_ptr<TSQuery, Deleter> query_;
    std::vector<Pattern> patterns_;
    std::string problem_;
};

} // namespace transom
