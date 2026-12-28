#pragma once

#include "TransomCore/Rope.h"

#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <vector>

struct TSTree;

namespace transom {

enum class StyleId : std::uint8_t {
    Plain,
    Keyword,
    String,
    Comment,
    Number,
    Constant,
    Type,
    Function,
    Variable,
    Property,
    Operator,
    Tag,
    Module,
};

struct ByteSpan {
    std::int64_t start = 0;
    std::int64_t length = 0;
    StyleId style = StyleId::Plain;
    friend bool operator==(const ByteSpan&, const ByteSpan&) = default;
};

struct LineHighlights {
    std::vector<ByteSpan> spans;
    // The line that closes a block opened on this one.
    std::optional<LineIndex> foldEnd;
    friend bool operator==(const LineHighlights&, const LineHighlights&) = default;
};

// A parse that can run on any thread while the document keeps changing.
class ParseJob {
public:
    ParseJob(Rope text, std::shared_ptr<TSTree> previous) : text_(std::move(text)), previous_(std::move(previous)) {}
    void run();

private:
    friend class PhpHighlighter;
    Rope text_;
    std::shared_ptr<TSTree> previous_;
    std::shared_ptr<TSTree> result_;
};

class PhpHighlighter {
public:
    PhpHighlighter();
    ~PhpHighlighter();
    PhpHighlighter(const PhpHighlighter&) = delete;
    PhpHighlighter& operator=(const PhpHighlighter&) = delete;
    PhpHighlighter(PhpHighlighter&&) = delete;
    PhpHighlighter& operator=(PhpHighlighter&&) = delete;

    // Call with the text before and after each change.
    void noteChange(const Rope& before, const Rope& after, ByteRange removed, std::int64_t insertedBytes);

    // Reparses what changed. Returns false when that takes longer than the budget, and the caller
    // should then run `startJob` in the background.
    bool parse(const Rope& text, double budgetMilliseconds);
    std::shared_ptr<ParseJob> startJob(const Rope& text);
    // Returns false when the text changed so much during the job that another is needed.
    bool finishJob(const ParseJob& job, const Rope& text, double budgetMilliseconds);

    // The ranges whose highlighting the last parse may have changed.
    std::vector<ByteRange> takeChangedRanges();
    [[nodiscard]] std::vector<LineHighlights> highlights(const Rope& text, LineIndex first, LineIndex end) const;
    [[nodiscard]] bool hasTree() const;

private:
    struct State;
    std::unique_ptr<State> state_;
};

} // namespace transom
