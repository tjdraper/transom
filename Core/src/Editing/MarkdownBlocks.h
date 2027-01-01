#pragma once

#include "MarkdownText.h"
#include "TransomCore/Positions.h"

#include <string_view>
#include <vector>

namespace transom {

// The lists and quotes of a Markdown file, which can have a `TypingPlace` in it, and the changes to its text that move
// something in or out of one. It's made for one command, and changes only the lines that the command is about.
class MarkdownBlocks : public MarkdownText {
public:
    MarkdownBlocks(std::string_view text, bool usesTabs, std::string_view lineBreak)
        : MarkdownText(text, usesTabs, lineBreak) {}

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
    [[nodiscard]] bool endsFootnote(const Line& line) const;
    [[nodiscard]] std::vector<NodeId> itemsIn(ByteRange selection) const;
    [[nodiscard]] NodeId itemAbove(NodeId item) const;
    // Moves items by some columns, to go on with another list when there is one.
    [[nodiscard]] Changes moved(const std::vector<NodeId>& items, int columns, const Node* before) const;
    [[nodiscard]] Changes withoutMarker(const Node& item, std::size_t place) const;
    [[nodiscard]] Changes withoutQuote(NodeId quote, std::size_t place) const;
};

} // namespace transom
