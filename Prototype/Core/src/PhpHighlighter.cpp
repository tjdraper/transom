#include "TransomCore/PhpHighlighter.h"

#include "PhpHighlightQuery.h"

#include <tree_sitter/api.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdlib>
#include <regex>
#include <string_view>
#include <utility>

extern "C" const TSLanguage* tree_sitter_php(void);

namespace transom {

namespace {

constexpr std::string_view kFoldQuery = R"([
  (compound_statement) (declaration_list) (enum_declaration_list) (array_creation_expression)
  (arguments) (formal_parameters) (match_block) (switch_block) (colon_block) (comment) (heredoc)
] @fold)";

using Clock = std::chrono::steady_clock;

struct ParserDeleter {
    void operator()(TSParser* parser) const { ts_parser_delete(parser); }
};
struct QueryDeleter {
    void operator()(TSQuery* query) const { ts_query_delete(query); }
};
struct CursorDeleter {
    void operator()(TSQueryCursor* cursor) const { ts_query_cursor_delete(cursor); }
};

using ParserPointer = std::unique_ptr<TSParser, ParserDeleter>;
using QueryPointer = std::unique_ptr<TSQuery, QueryDeleter>;

ParserPointer makeParser() {
    ParserPointer parser(ts_parser_new());
    ts_parser_set_language(parser.get(), tree_sitter_php());
    return parser;
}

QueryPointer makeQuery(std::string_view source) {
    std::uint32_t errorOffset = 0;
    TSQueryError error = TSQueryErrorNone;
    QueryPointer query(ts_query_new(tree_sitter_php(), source.data(), static_cast<std::uint32_t>(source.size()),
                                    &errorOffset, &error));
    if (!query) {
        std::abort();
    }
    return query;
}

std::shared_ptr<TSTree> share(TSTree* tree) {
    return tree ? std::shared_ptr<TSTree>(tree, ts_tree_delete) : nullptr;
}

const char* readRope(void* payload, std::uint32_t offset, TSPoint /*position*/, std::uint32_t* count) {
    const Rope::Chunk chunk = static_cast<const Rope*>(payload)->chunk({offset});
    const auto skipped = chunk.text.empty() ? 0 : static_cast<std::size_t>(offset - chunk.start.value);
    *count = static_cast<std::uint32_t>(chunk.text.size() - skipped);
    return chunk.text.data() + skipped;
}

bool isPastDeadline(TSParseState* state) {
    return Clock::now() > *static_cast<const Clock::time_point*>(state->payload);
}

std::shared_ptr<TSTree> parseRope(TSParser* parser, const Rope& text, const TSTree* previous,
                                  std::optional<Clock::time_point> deadline) {
    Rope source = text;
    const TSInput input{.payload = &source, .read = readRope, .encoding = TSInputEncodingUTF8, .decode = nullptr};
    if (!deadline) {
        return share(ts_parser_parse(parser, previous, input));
    }
    const TSParseOptions options{.payload = &*deadline, .progress_callback = isPastDeadline};
    auto tree = share(ts_parser_parse_with_options(parser, previous, input, options));
    if (!tree) {
        ts_parser_reset(parser);
    }
    return tree;
}

TSPoint point(const Rope& text, ByteOffset offset) {
    const LineIndex line = text.line(offset);
    return {.row = static_cast<std::uint32_t>(line.value),
            .column = static_cast<std::uint32_t>(offset - text.lineStart(line))};
}

StyleId styleNamed(std::string_view capture) {
    static constexpr std::array<std::pair<std::string_view, StyleId>, 14> kStyles{{
        {"keyword", StyleId::Keyword},
        {"string", StyleId::String},
        {"comment", StyleId::Comment},
        {"number", StyleId::Number},
        {"constant", StyleId::Constant},
        {"type", StyleId::Type},
        {"constructor", StyleId::Type},
        {"function", StyleId::Function},
        {"variable", StyleId::Variable},
        {"property", StyleId::Property},
        {"operator", StyleId::Operator},
        {"tag", StyleId::Tag},
        {"module", StyleId::Module},
        {"attribute", StyleId::Type},
    }};
    const std::string_view family = capture.substr(0, capture.find('.'));
    for (const auto& [name, style] : kStyles) {
        if (name == family) {
            return style;
        }
    }
    return StyleId::Plain;
}

struct Predicate {
    enum class Kind : std::uint8_t { Equals, Matches, AnyOf };
    Kind kind = Kind::Equals;
    std::uint32_t capture = 0;
    std::vector<std::string> values;
    std::regex pattern;

    [[nodiscard]] bool accepts(const std::string& text) const {
        if (kind == Kind::Matches) {
            return std::regex_search(text, pattern);
        }
        return std::ranges::find(values, text) != values.end();
    }
};

class CompiledQuery {
public:
    explicit CompiledQuery(std::string_view source) : query(makeQuery(source)) {
        const std::uint32_t captures = ts_query_capture_count(query.get());
        for (std::uint32_t index = 0; index < captures; ++index) {
            std::uint32_t length = 0;
            const char* name = ts_query_capture_name_for_id(query.get(), index, &length);
            styles.push_back(styleNamed({name, length}));
        }
        const std::uint32_t patterns = ts_query_pattern_count(query.get());
        for (std::uint32_t index = 0; index < patterns; ++index) {
            predicates.push_back(readPredicates(index));
        }
    }

    QueryPointer query;
    std::vector<StyleId> styles;
    std::vector<std::vector<Predicate>> predicates;

private:
    [[nodiscard]] std::string stringValue(std::uint32_t id) const {
        std::uint32_t length = 0;
        const char* value = ts_query_string_value_for_id(query.get(), id, &length);
        return {value, length};
    }

    [[nodiscard]] std::vector<Predicate> readPredicates(std::uint32_t pattern) const {
        std::uint32_t count = 0;
        const TSQueryPredicateStep* steps = ts_query_predicates_for_pattern(query.get(), pattern, &count);
        std::vector<Predicate> result;
        for (std::uint32_t start = 0; start < count;) {
            std::uint32_t end = start;
            while (steps[end].type != TSQueryPredicateStepTypeDone) {
                ++end;
            }
            Predicate predicate;
            const std::string name = stringValue(steps[start].value_id);
            predicate.capture = steps[start + 1].value_id;
            for (std::uint32_t step = start + 2; step < end; ++step) {
                predicate.values.push_back(stringValue(steps[step].value_id));
            }
            if (name == "match?") {
                predicate.kind = Predicate::Kind::Matches;
                predicate.pattern = std::regex(predicate.values.front(), std::regex::ECMAScript | std::regex::optimize);
            } else if (name == "any-of?") {
                predicate.kind = Predicate::Kind::AnyOf;
            }
            result.push_back(std::move(predicate));
            start = end + 1;
        }
        return result;
    }
};

// Compiling these takes longer than parsing a small file, so every document shares them.
const CompiledQuery& sharedHighlightQuery() {
    static const CompiledQuery kQuery{kPhpHighlightQuery};
    return kQuery;
}

const CompiledQuery& sharedFoldQuery() {
    static const CompiledQuery kQuery{kFoldQuery};
    return kQuery;
}

ByteRange nodeRange(TSNode node) {
    return {.start = {ts_node_start_byte(node)}, .end = {ts_node_end_byte(node)}};
}

} // namespace

void ParseJob::run() {
    const ParserPointer parser = makeParser();
    result_ = parseRope(parser.get(), text_, previous_.get(), std::nullopt);
}

struct PhpHighlighter::State {
    ParserPointer parser = makeParser();
    const CompiledQuery& highlightQuery = sharedHighlightQuery();
    const CompiledQuery& foldQuery = sharedFoldQuery();
    std::unique_ptr<TSQueryCursor, CursorDeleter> cursor{ts_query_cursor_new()};
    std::shared_ptr<TSTree> tree;
    std::vector<ByteRange> changed;
    // Edits made since the running job took its copy of the text.
    std::vector<TSInputEdit> editsDuringJob;
    bool isJobRunning = false;

    void adopt(std::shared_ptr<TSTree> updated) {
        if (tree) {
            std::uint32_t count = 0;
            TSRange* ranges = ts_tree_get_changed_ranges(tree.get(), updated.get(), &count);
            for (std::uint32_t index = 0; index < count; ++index) {
                changed.push_back({.start = {ranges[index].start_byte}, .end = {ranges[index].end_byte}});
            }
            std::free(ranges);
        } else {
            changed.push_back({.start = {0}, .end = {ts_node_end_byte(ts_tree_root_node(updated.get()))}});
        }
        tree = std::move(updated);
    }

    [[nodiscard]] bool accepts(const TSQueryMatch& match, const CompiledQuery& query, const Rope& text) const {
        for (const Predicate& predicate : query.predicates[match.pattern_index]) {
            for (std::uint16_t index = 0; index < match.capture_count; ++index) {
                const TSQueryCapture& capture = match.captures[index];
                if (capture.index == predicate.capture && !predicate.accepts(text.string(nodeRange(capture.node)))) {
                    return false;
                }
            }
        }
        return true;
    }
};

PhpHighlighter::PhpHighlighter() : state_(std::make_unique<State>()) {}
PhpHighlighter::~PhpHighlighter() = default;

bool PhpHighlighter::hasTree() const {
    return state_->tree != nullptr;
}

void PhpHighlighter::noteChange(const Rope& before, const Rope& after, ByteRange removed, std::int64_t insertedBytes) {
    const ByteOffset newEnd = removed.start + insertedBytes;
    const TSInputEdit edit{
        .start_byte = static_cast<std::uint32_t>(removed.start.value),
        .old_end_byte = static_cast<std::uint32_t>(removed.end.value),
        .new_end_byte = static_cast<std::uint32_t>(newEnd.value),
        .start_point = point(before, removed.start),
        .old_end_point = point(before, removed.end),
        .new_end_point = point(after, newEnd),
    };
    if (state_->tree) {
        ts_tree_edit(state_->tree.get(), &edit);
    }
    if (state_->isJobRunning) {
        state_->editsDuringJob.push_back(edit);
    }
}

bool PhpHighlighter::parse(const Rope& text, double budgetMilliseconds) {
    if (state_->isJobRunning) {
        return true;
    }
    const auto deadline = Clock::now() + std::chrono::duration_cast<Clock::duration>(
                                             std::chrono::duration<double, std::milli>(budgetMilliseconds));
    auto tree = parseRope(state_->parser.get(), text, state_->tree.get(), deadline);
    if (!tree) {
        return false;
    }
    state_->adopt(std::move(tree));
    return true;
}

std::shared_ptr<ParseJob> PhpHighlighter::startJob(const Rope& text) {
    state_->isJobRunning = true;
    state_->editsDuringJob.clear();
    return std::make_shared<ParseJob>(text, state_->tree ? share(ts_tree_copy(state_->tree.get())) : nullptr);
}

bool PhpHighlighter::finishJob(const ParseJob& job, const Rope& text, double budgetMilliseconds) {
    state_->isJobRunning = false;
    auto tree = share(ts_tree_copy(job.result_.get()));
    for (const TSInputEdit& edit : state_->editsDuringJob) {
        ts_tree_edit(tree.get(), &edit);
    }
    const bool isCurrent = state_->editsDuringJob.empty();
    state_->editsDuringJob.clear();
    state_->adopt(std::move(tree));
    return isCurrent || parse(text, budgetMilliseconds);
}

std::vector<ByteRange> PhpHighlighter::takeChangedRanges() {
    return std::exchange(state_->changed, {});
}

std::vector<LineHighlights> PhpHighlighter::highlights(const Rope& text, LineIndex first, LineIndex end) const {
    std::vector<LineHighlights> lines(static_cast<std::size_t>(end.value - first.value));
    if (!state_->tree) {
        return lines;
    }
    const ByteRange range{.start = text.lineStart(first), .end = text.lineEnd(end - 1)};
    const TSNode root = ts_tree_root_node(state_->tree.get());
    TSQueryCursor* cursor = state_->cursor.get();
    ts_query_cursor_set_byte_range(cursor, static_cast<std::uint32_t>(range.start.value),
                                   static_cast<std::uint32_t>(range.end.value));

    struct Capture {
        ByteRange range;
        std::uint16_t pattern;
        StyleId style;
    };
    std::vector<Capture> captures;
    TSQueryMatch match{};
    std::uint32_t captureIndex = 0;
    ts_query_cursor_exec(cursor, state_->highlightQuery.query.get(), root);
    while (ts_query_cursor_next_capture(cursor, &match, &captureIndex)) {
        const TSQueryCapture& capture = match.captures[captureIndex];
        if (state_->accepts(match, state_->highlightQuery, text)) {
            captures.push_back({.range = nodeRange(capture.node),
                                .pattern = match.pattern_index,
                                .style = state_->highlightQuery.styles[capture.index]});
        }
    }
    // Inner nodes paint over outer ones, and a later pattern over an earlier one.
    std::ranges::stable_sort(captures, [](const Capture& left, const Capture& right) {
        if (left.range.start != right.range.start) {
            return left.range.start < right.range.start;
        }
        if (left.range.end != right.range.end) {
            return left.range.end > right.range.end;
        }
        return left.pattern < right.pattern;
    });

    std::vector<StyleId> styles(static_cast<std::size_t>(std::max<std::int64_t>(range.length(), 0)), StyleId::Plain);
    for (const Capture& capture : captures) {
        const std::int64_t from = std::max(capture.range.start, range.start) - range.start;
        const std::int64_t until = std::min(capture.range.end, range.end) - range.start;
        for (std::int64_t position = from; position < until; ++position) {
            styles[static_cast<std::size_t>(position)] = capture.style;
        }
    }
    for (std::size_t index = 0; index < lines.size(); ++index) {
        const LineIndex line = first + static_cast<std::int64_t>(index);
        const std::int64_t start = text.lineStart(line) - range.start;
        const std::int64_t length = text.lineEnd(line) - range.start - start;
        for (std::int64_t position = 0; position < length;) {
            const StyleId style = styles[static_cast<std::size_t>(start + position)];
            std::int64_t runEnd = position + 1;
            while (runEnd < length && styles[static_cast<std::size_t>(start + runEnd)] == style) {
                ++runEnd;
            }
            if (style != StyleId::Plain) {
                lines[index].spans.push_back({.start = position, .length = runEnd - position, .style = style});
            }
            position = runEnd;
        }
    }

    ts_query_cursor_exec(cursor, state_->foldQuery.query.get(), root);
    while (ts_query_cursor_next_match(cursor, &match)) {
        const TSNode node = match.captures[0].node;
        const auto start = static_cast<std::int64_t>(ts_node_start_point(node).row);
        const auto last = static_cast<std::int64_t>(ts_node_end_point(node).row);
        if (start < first.value || start >= end.value || last < start + 2) {
            continue;
        }
        auto& foldEnd = lines[static_cast<std::size_t>(start - first.value)].foldEnd;
        foldEnd = std::max(foldEnd.value_or(LineIndex{0}), LineIndex{last});
    }
    return lines;
}

} // namespace transom
