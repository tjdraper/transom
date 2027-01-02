#pragma once

#include "Surroundings.h"

#include <cstddef>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

// Works out how far lines are indented, from the lines above them and what `Languages/` says about the
// language. All of it is in columns.
class Indenter {
public:
    Indenter(const Document& document, Surroundings& around) : around_(around), step_(document.indentation().columns) {}

    // For a new line, going by the text before `offset` on its own line.
    [[nodiscard]] int after(ByteOffset offset);
    // For a line that's already there, going by the lines above it and what it starts with.
    [[nodiscard]] int expected(LineIndex index);
    [[nodiscard]] int step() const { return step_; }

    // The last bracket before `offset` on its line that isn't closed before it.
    [[nodiscard]] std::optional<std::size_t> openBracket(ByteOffset offset);
    // Whether a statement goes on after `line`, as when nothing ends it.
    [[nodiscard]] bool isUnfinished(const SurroundingLine& line) { return isUnfinished(line, line.text.size()); }
    // Where the statement that `line` is part of starts, in columns.
    [[nodiscard]] int startOfStatement(const SurroundingLine& line);
    // What a tag that ends at `offset` is named, when it's one that something has to close.
    [[nodiscard]] std::optional<std::string> openedTag(ByteOffset offset);
    // The innermost tag that's open at `offset`, when nothing below closes it.
    [[nodiscard]] std::optional<std::string> enclosingTag(ByteOffset offset);
    // Whether a tag before `offset` on its line isn't closed before it.
    [[nodiscard]] bool hasOpenTag(ByteOffset offset);
    // Whether the lines below have what closes a bracket or a tag at the end of `line`, going by how they're indented.
    [[nodiscard]] bool isClosedBelow(const SurroundingLine& line, std::string_view closer);
    // Whether a block that's opened after the bracket at `bracket` is still open at `offset`, as in `f(function()`.
    [[nodiscard]] bool isInBlock(ByteOffset bracket, ByteOffset offset);
    [[nodiscard]] const SurroundingLine* lineAbove(LineIndex index);

private:
    struct Brackets {
        std::vector<std::size_t> open;
        std::vector<std::size_t> closing;
    };
    struct Tags {
        int open = 0;
        // Ends with a tag that starts on a line above.
        bool endsEarlierTag = false;
        bool isLastSelfClosing = false;
    };

    // The words of a line that open and close blocks, for a language whose `module.json` names them.
    struct Blocks {
        std::vector<std::size_t> open;
        int closed = 0;
    };

    [[nodiscard]] static Brackets brackets(const SurroundingLine& line, std::size_t end);
    [[nodiscard]] static Tags tags(const SurroundingLine& line, std::size_t end, const LanguageInfo& info);
    [[nodiscard]] int afterComment(const SurroundingLine& line, std::string_view text, int base) const;
    [[nodiscard]] bool opensBlock(std::string_view code, const LanguageInfo& info) const;
    [[nodiscard]] bool isUnfinished(const SurroundingLine& line, std::size_t end);
    [[nodiscard]] bool isInList(const SurroundingLine& line);
    // The names of the tags that are open at `offset`, from the outermost, and whether it's inside the last one.
    struct OpenTags {
        std::vector<std::string> names;
        std::vector<LineIndex> lines;
        bool isInTag = false;
    };
    [[nodiscard]] OpenTags openTags(ByteOffset offset);
    [[nodiscard]] int outdented(LineIndex index, std::string_view word, int columns, const LanguageInfo& info);
    [[nodiscard]] static Blocks blocks(const SurroundingLine& line, std::size_t end, const LanguageInfo& info);
    // How far in what follows `line` is because of the blocks on it, and nothing when it opens none.
    [[nodiscard]] std::optional<int> insideBlock(const SurroundingLine& line, std::size_t end, int base,
                                                 const LanguageInfo& info);
    // Where the `if` or the loop starts that still waits for its `then` or `do` at `end`.
    [[nodiscard]] std::optional<int> startOfHeader(const SurroundingLine& line, std::size_t end,
                                                   const LanguageInfo& info);
    // Whether a line is in this language, since what's around it in Markdown isn't.
    [[nodiscard]] bool isIn(const LanguageInfo& info, const SurroundingLine& line) {
        return around_.language(line.start + static_cast<std::int64_t>(line.indent())) == &info;
    }
    // Where the block starts that's still open above a line.
    [[nodiscard]] std::optional<int> startOfBlock(LineIndex index, const LanguageInfo& info);

    Surroundings& around_;
    int step_;
};

// The word a line starts with, inside the marks of a template's tag.
std::string_view firstWord(std::string_view line);
bool contains(std::span<const std::string_view> words, std::string_view word);

} // namespace transom
