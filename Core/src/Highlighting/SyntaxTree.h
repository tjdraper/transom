#pragma once

#include "Grammar.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/Styles.h"

#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>

struct TSTree;

namespace transom {

struct TextEdit {
    ByteRange removed;
    std::int64_t inserted = 0;
};

// The lines a fold hides: those after `start`, up to and including `lastHidden`.
struct Fold {
    LineIndex start;
    LineIndex lastHidden;
    friend bool operator==(const Fold&, const Fold&) = default;
};

// A text's syntax: a tree for its language, and one for each piece of another language inside it, to any
// depth. An edit reparses only the trees it touches.
class SyntaxTree {
public:
    explicit SyntaxTree(std::int32_t grammar);
    ~SyntaxTree();
    SyntaxTree(const SyntaxTree& other);
    SyntaxTree& operator=(const SyntaxTree&) = delete;
    SyntaxTree(SyntaxTree&&) noexcept;
    SyntaxTree& operator=(SyntaxTree&&) noexcept;

    // Moves everything with the text. What it says about the edited part is wrong until `update`.
    void edit(const Rope& before, const Rope& after, const TextEdit& edit);
    // Whether anything was edited since the last `update` that finished.
    [[nodiscard]] bool isCurrent() const { return isCurrent_; }
    // Parses what changed. Returns false when there's more to do: when the deadline passes, or when it comes
    // to a grammar that hasn't been compiled yet. That can take longer than parsing, so without a deadline,
    // it first returns with what it has to show. What it got done is kept, and calling it again goes on.
    bool update(const Rope& text, const Deadline& deadline);
    // The ranges whose styles updates may have changed since this was last called.
    std::vector<ByteRange> takeChanged();

    // One style for each byte of `range`.
    [[nodiscard]] std::vector<StyleId> styles(const Rope& text, ByteRange range) const;
    // Those that start in `range`, by line, with one for each line.
    [[nodiscard]] std::vector<Fold> folds(const Rope& text, ByteRange range) const;

    // The grammars that read the character at `offset`, from the file's own to the innermost.
    [[nodiscard]] std::vector<std::int32_t> grammarsAt(ByteOffset offset) const;
    // The bracket that belongs with the one at `offset`. Nothing when there's none, or when the tree can't tell.
    [[nodiscard]] std::optional<ByteOffset> matchingBracket(const Rope& text, ByteOffset offset) const;
    // Whether what starts at `offset` is between the tags of a JSX element, where a comment needs braces.
    [[nodiscard]] bool isBetweenJsxTags(ByteOffset offset) const;

    // The names of the grammars that couldn't read some of what they were given, for the tests.
    [[nodiscard]] std::vector<std::string> grammarsWithErrors() const;

private:
    struct Layer;
    struct Injection;
    class Updater;
    class Painter;
    struct Reading {
        const Layer* layer = nullptr;
        ByteOffset start;
    };
    // The layers that read the character at `offset`, from the root inwards.
    [[nodiscard]] std::vector<Reading> readings(ByteOffset offset) const;

    std::unique_ptr<Layer> root_;
    std::vector<ByteRange> changed_;
    bool isCurrent_ = false;
};

} // namespace transom
