#include "Query.h"

#include <algorithm>
#include <span>
#include <utility>

namespace transom {

namespace {

// No name or mark is longer, and matching a regular expression can use stack for every character.
constexpr std::int64_t kLongestTested = 512;

std::string lowercase(std::string text) {
    std::ranges::transform(text, text.begin(), [](char character) {
        return character >= 'A' && character <= 'Z' ? static_cast<char>(character - 'A' + 'a') : character;
    });
    return text;
}

struct CursorDeleter {
    void operator()(TSQueryCursor* cursor) const { ts_query_cursor_delete(cursor); }
};

TSQueryCursor* sharedCursor() {
    // Making one costs more than a small query.
    thread_local const std::unique_ptr<TSQueryCursor, CursorDeleter> kCursor(ts_query_cursor_new());
    return kCursor.get();
}

bool isPastDeadline(TSQueryCursorState* state) {
    return std::chrono::steady_clock::now() >
           *static_cast<const std::chrono::steady_clock::time_point*>(state->payload);
}

} // namespace

ByteRange rangeOf(TSNode node) {
    return {.start = {ts_node_start_byte(node)}, .end = {ts_node_end_byte(node)}};
}

Query::Query(const TSLanguage* language, std::string_view source) {
    // Tree-sitter reads all of a parser's states even for this, which takes 10 milliseconds for a large one.
    if (source.empty()) {
        return;
    }
    std::uint32_t errorOffset = 0;
    TSQueryError error = TSQueryErrorNone;
    query_.reset(
        ts_query_new(language, source.data(), static_cast<std::uint32_t>(source.size()), &errorOffset, &error));
    if (!query_) {
        const std::size_t offset = std::min<std::size_t>(errorOffset, source.size());
        problem_ = "error " + std::to_string(error) + " at: " + std::string(source.substr(offset, 80));
        return;
    }
    const std::uint32_t count = ts_query_pattern_count(query_.get());
    patterns_.resize(count);
    for (std::uint32_t index = 0; index < count; ++index) {
        readPattern(index);
    }
    if (!problem_.empty()) {
        query_.reset();
    }
}

std::string Query::stringValue(std::uint32_t id) const {
    std::uint32_t length = 0;
    const char* value = ts_query_string_value_for_id(query_.get(), id, &length);
    return {value, length};
}

void Query::readPattern(std::uint32_t index) {
    std::uint32_t count = 0;
    const TSQueryPredicateStep* first = ts_query_predicates_for_pattern(query_.get(), index, &count);
    std::vector<TSQueryPredicateStep> steps;
    for (const TSQueryPredicateStep& step : std::span(first, count)) {
        if (step.type != TSQueryPredicateStepTypeDone) {
            steps.push_back(step);
            continue;
        }
        addPredicate(patterns_[index], steps);
        steps.clear();
    }
}

void Query::addPredicate(Pattern& pattern, const std::vector<TSQueryPredicateStep>& steps) {
    std::string name = stringValue(steps.front().value_id);
    if (name == "set!" && (steps.size() == 2 || steps.size() == 3)) {
        pattern.settings.push_back({.name = stringValue(steps[1].value_id),
                                    .value = steps.size() == 3 ? stringValue(steps[2].value_id) : std::string()});
        return;
    }
    Predicate predicate;
    predicate.isNegated = name.starts_with("not-");
    if (predicate.isNegated) {
        name.erase(0, 4);
    }
    const bool isMatch = name == "match?";
    const bool isKnown = isMatch || name == "eq?" || name == "any-of?" || name == "any-of-ignoring-case?";
    const bool isWellFormed = steps.size() >= 3 && steps[1].type == TSQueryPredicateStepTypeCapture &&
                              std::ranges::all_of(steps.begin() + 2, steps.end(), [](const TSQueryPredicateStep& step) {
                                  return step.type == TSQueryPredicateStepTypeString;
                              });
    if (!isKnown || !isWellFormed) {
        problem_ = "unknown predicate, or one with the wrong arguments: #" + name;
        return;
    }
    predicate.capture = steps[1].value_id;
    for (auto step = steps.begin() + 2; step != steps.end(); ++step) {
        predicate.values.push_back(stringValue(step->value_id));
    }
    if (isMatch) {
        predicate.kind = Predicate::Kind::Matches;
        try {
            predicate.pattern = std::regex(predicate.values.front(), std::regex::ECMAScript | std::regex::optimize);
        } catch (const std::regex_error&) {
            problem_ = "a regular expression that can't be read: " + predicate.values.front();
        }
    } else {
        if (name == "any-of-ignoring-case?") {
            predicate.kind = Predicate::Kind::AnyOfIgnoringCase;
            std::ranges::transform(predicate.values, predicate.values.begin(), lowercase);
        }
        std::ranges::sort(predicate.values);
    }
    pattern.predicates.push_back(std::move(predicate));
}

bool Query::Predicate::accepts(const std::string& text) const {
    switch (kind) {
    case Kind::AnyOf:
        return std::ranges::binary_search(values, text) != isNegated;
    case Kind::AnyOfIgnoringCase:
        return std::ranges::binary_search(values, lowercase(text)) != isNegated;
    case Kind::Matches:
        break;
    }
    try {
        return std::regex_search(text, pattern) != isNegated;
    } catch (const std::regex_error&) {
        return false;
    }
}

bool Query::accepts(const TSQueryMatch& match, const Rope& text) const {
    const std::span captures(match.captures, match.capture_count);
    return std::ranges::all_of(patterns_[match.pattern_index].predicates, [&](const Predicate& predicate) {
        return std::ranges::all_of(captures, [&](const TSQueryCapture& capture) {
            if (capture.index != predicate.capture) {
                return true;
            }
            const ByteRange range = rangeOf(capture.node);
            return range.length() <= kLongestTested && predicate.accepts(text.string(range));
        });
    });
}

std::vector<std::string> Query::captureNames() const {
    std::vector<std::string> names;
    const std::uint32_t count = query_ ? ts_query_capture_count(query_.get()) : 0;
    for (std::uint32_t index = 0; index < count; ++index) {
        std::uint32_t length = 0;
        const char* name = ts_query_capture_name_for_id(query_.get(), index, &length);
        names.emplace_back(name, length);
    }
    return names;
}

std::optional<std::uint32_t> Query::capture(std::string_view name) const {
    const std::vector<std::string> names = captureNames();
    const auto found = std::ranges::find(names, name);
    return found == names.end() ? std::nullopt
                                : std::optional(static_cast<std::uint32_t>(std::distance(names.begin(), found)));
}

const std::string* Query::setting(std::uint32_t pattern, std::string_view name) const {
    const std::vector<Setting>& settings = patterns_[pattern].settings;
    const auto found = std::ranges::find(settings, name, &Setting::name);
    return found == settings.end() ? nullptr : &found->value;
}

bool Query::eachMatch(TSNode node, const Rope& text, ByteRange range, const Deadline& deadline,
                      const Visit& visit) const {
    if (isEmpty()) {
        return true;
    }
    TSQueryCursor* cursor = sharedCursor();
    // An end of zero means no end at all.
    ts_query_cursor_set_byte_range(cursor, static_cast<std::uint32_t>(range.start.value),
                                   static_cast<std::uint32_t>(std::max<std::int64_t>(range.end.value, 1)));
    std::chrono::steady_clock::time_point latest;
    TSQueryCursorOptions options{};
    if (deadline) {
        latest = *deadline;
        options = {.payload = &latest, .progress_callback = isPastDeadline};
    }
    ts_query_cursor_exec_with_options(cursor, query_.get(), node, &options);
    TSQueryMatch match{};
    while (ts_query_cursor_next_match(cursor, &match)) {
        if (accepts(match, text)) {
            visit(match);
        }
    }
    return !deadline || std::chrono::steady_clock::now() <= latest;
}

} // namespace transom
