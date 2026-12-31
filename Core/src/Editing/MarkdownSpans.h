#pragma once

#include "../Markdown/Tree.h"
#include "MarkdownEdits.h"
#include "TransomCore/Document.h"

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

// What's bold, or a link, or the like in the lines of a Markdown file, and the changes that make more or less of it so.
// Marks that aren't about the selection stay as they are. Every result is read again before it's used, since where
// Markdown takes `**` for a mark depends on what's around it.
class MarkdownSpans {
public:
    MarkdownSpans(std::string_view text, const std::vector<Selection>& selections);

    // For `Strong`, `Emphasis`, `Strikethrough`, and `CodeSpan`. Nothing when it can't be done there.
    [[nodiscard]] std::optional<FormattedMarkdown> toggled(markdown::NodeKind kind) const;
    // Makes a link of what's selected, with the cursor where its address goes. In one, it selects the address.
    [[nodiscard]] std::optional<FormattedMarkdown> linked() const;

private:
    using NodeId = markdown::NodeId;
    using Node = markdown::Node;
    using NodeKind = markdown::NodeKind;

    struct Range {
        std::size_t start = 0;
        std::size_t end = 0;
        [[nodiscard]] bool contains(std::size_t offset) const { return start <= offset && offset < end; }
        [[nodiscard]] bool meets(const Range& other) const { return start < other.end && other.start < end; }
        friend bool operator==(const Range&, const Range&) = default;
    };
    struct Block {
        NodeId id = markdown::kNoNode;
        NodeKind kind = NodeKind::Paragraph;
        Range text;
    };
    // The text as it's shown, byte by byte, with how it looks and where it's from.
    struct Shown {
        std::string text;
        std::vector<std::uint32_t> styles;
        std::vector<std::size_t> sources;
    };
    struct Reading {
        explicit Reading(std::string_view text);
        void readInside(std::size_t block);
        [[nodiscard]] Shown shown(std::size_t block) const;

        markdown::Tree tree;
        std::vector<Block> blocks;
        std::vector<bool> isRead;
    };
    // Something with marks around it.
    struct Span {
        NodeId id = markdown::kNoNode;
        Range whole;
        Range inside;
    };
    struct Unit {
        Range source;
        bool isWanted = false;
        bool isBlank = false;
        bool isPunctuation = false;
        // What it says, when that isn't how it's written.
        std::string literal;
    };
    // What's tried until the result reads as it should.
    struct Attempt {
        bool usesOtherMark = false;
        bool leavesOutPunctuation = false;
        bool isEscaped = false;
    };
    struct Change {
        NodeKind kind = NodeKind::Strong;
        bool isAdding = true;
        std::vector<Range> targets;
        // Those that change, or are joined to what does.
        std::vector<Span> spans;
        Attempt attempt;
        std::vector<Range> runs;
        std::vector<MarkdownEdit> edits;
    };
    // What a cursor with nothing selected does.
    struct AtCursor {
        std::optional<Range> target;
        std::vector<MarkdownEdit> edits;
        std::size_t place = 0;
        bool isPossible = false;
    };

    struct Links {
        std::vector<MarkdownEdit> edits;
        std::vector<Selection> selections;
        // Where the text of each new one starts.
        std::vector<std::size_t> made;
        std::size_t end = 0;
        bool isPossible = false;
    };

    [[nodiscard]] static Range rangeOf(const Node& node);
    [[nodiscard]] std::string_view slice(Range range) const {
        return text_.substr(range.start, range.end - range.start);
    }
    [[nodiscard]] Span spanOf(NodeId id) const;
    // The outermost of a kind in a block.
    [[nodiscard]] std::vector<Span> spansIn(std::size_t block, NodeKind kind) const;
    [[nodiscard]] std::optional<std::size_t> blockAt(std::size_t offset) const;
    [[nodiscard]] bool isEmptyPlace(std::size_t offset) const;
    [[nodiscard]] std::optional<Range> wordAround(std::size_t offset, Range within) const;

    [[nodiscard]] AtCursor atCursor(std::size_t cursor, NodeKind kind) const;
    [[nodiscard]] AtCursor atBlank(std::size_t cursor, NodeKind kind) const;
    [[nodiscard]] std::optional<FormattedMarkdown> changed(NodeKind kind, const std::vector<Range>& targets,
                                                           const std::vector<Selection>& selections) const;
    [[nodiscard]] bool isAdding(NodeKind kind, const std::vector<Range>& targets, bool& isAnything) const;
    void change(std::size_t block, Change& change) const;
    [[nodiscard]] std::vector<Unit> unitsOf(NodeId parent, bool isInKind, Change& change) const;
    void addText(const Node& node, bool isInKind, const Change& change, std::vector<Unit>& units) const;
    void addRuns(const std::vector<Unit>& units, Change& change) const;
    void addMarks(Change& change) const;
    void addCodeMarks(Change& change) const;
    void escapeCode(std::size_t block, Change& change) const;
    [[nodiscard]] bool isAsMeant(std::size_t block, const Change& change, const Shown& after) const;

    void addLink(const Selection& selection, bool isEscaped, Links& links) const;
    // Where a link's address is, or nothing when it's kept somewhere else.
    [[nodiscard]] std::optional<Range> addressOf(NodeId link) const;
    [[nodiscard]] NodeId linkMeeting(std::size_t block, Range range) const;
    [[nodiscard]] Range withWholeSpans(std::size_t block, Range range) const;

    std::string_view text_;
    const std::vector<Selection>& selections_;
    Reading reading_;
};

} // namespace transom
