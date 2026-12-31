#pragma once

#include "../Markdown/Tree.h"
#include "TransomCore/Document.h"
#include "TransomCore/Positions.h"

#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

// The lists and quotes of a Markdown file, which can have a `TypingPlace` in it, and the changes to its text that move
// something in or out of one. It's made for one command, and changes only the lines that the command is about.
class MarkdownBlocks {
public:
    // The changes are in order, and each counts in the text as it was.
    using Changes = std::vector<TextChange>;

    MarkdownBlocks(std::string_view text, bool usesTabs, std::string_view lineBreak);

    // Moves the items that a selection starts, or the one it's in, below the item before them. With all that's inside
    // them. Nothing when there's no place to move them to.
    [[nodiscard]] Changes indented(ByteRange selection) const;
    [[nodiscard]] Changes outdented(ByteRange selection) const;
    // Takes off the innermost of what a line starts with, when `place` is where its text begins: a task's box, then
    // an item's marker, or a `>`.
    [[nodiscard]] Changes withoutMark(ByteOffset place) const;
    // What Return changes in an item or a quote. Nothing when it only starts a paragraph.
    [[nodiscard]] Changes nextLine(ByteRange selection) const;

private:
    using NodeId = markdown::NodeId;
    using Node = markdown::Node;

    struct Line {
        std::size_t start = 0;
        // Before its line break.
        std::size_t end = 0;
        // Where the first thing is that isn't a space or a `>`.
        std::size_t text = 0;
    };

    // Whether nothing's written from there to the end of the line.
    [[nodiscard]] bool isEmptyFrom(std::size_t offset, const Line& line) const;
    [[nodiscard]] Line lineAt(std::size_t offset) const;
    [[nodiscard]] std::optional<Line> lineBefore(const Line& line) const;
    [[nodiscard]] std::string_view slice(std::size_t start, std::size_t end) const {
        return text_.substr(start, end - start);
    }
    [[nodiscard]] int column(std::size_t offset) const;
    [[nodiscard]] static std::size_t startOf(const Node& node) {
        return static_cast<std::size_t>(node.source.start.value);
    }
    [[nodiscard]] static std::size_t endOf(const Node& node) { return static_cast<std::size_t>(node.source.end.value); }
    [[nodiscard]] std::size_t markerEnd(const Node& item) const;
    [[nodiscard]] std::size_t textStart(const Node& item) const;

    [[nodiscard]] std::vector<NodeId> itemsIn(ByteRange selection) const;
    [[nodiscard]] NodeId itemAbove(NodeId item) const;
    // Moves items by some columns, to go on with another list when there is one.
    [[nodiscard]] Changes moved(const std::vector<NodeId>& items, int columns, const Node* before) const;
    // What moves a line's text by some columns.
    [[nodiscard]] TextChange shifted(const Line& line, std::size_t text, std::size_t textEnd, int columns,
                                     std::string_view newText) const;
    [[nodiscard]] Changes withoutMarker(const Node& item, std::size_t place) const;
    [[nodiscard]] Changes withoutQuote(NodeId quote, std::size_t place) const;
    // What goes in front of a line's text to keep it apart from a paragraph right above.
    [[nodiscard]] std::string gapAbove(const Line& line, std::size_t mark) const;

    std::string_view text_;
    bool usesTabs_;
    std::string lineBreak_;
    markdown::Tree tree_;
};

} // namespace transom
