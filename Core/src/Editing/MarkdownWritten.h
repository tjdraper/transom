#pragma once

#include "../Markdown/WrittenBlocks.h"
#include "MarkdownEdits.h"
#include "MarkdownText.h"
#include "TransomCore/Positions.h"

#include <cstddef>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

// What's edited as its code in a Markdown file's preview: HTML, what doesn't show, and a file's settings. Keys do what
// they do in the code there, apart from those at its edges.
class MarkdownWritten : public MarkdownText {
public:
    MarkdownWritten(std::string_view text, bool usesTabs, std::string_view lineBreak)
        : MarkdownText(text, usesTabs, lineBreak), blocks_(markdown::writtenBlocks(text, tree_)) {}

    // Whether all of a selection is in the code of one block.
    [[nodiscard]] bool isWithin(ByteRange range) const;
    // Whether a place is where one starts, or ends.
    [[nodiscard]] bool startsAt(ByteOffset place) const;
    [[nodiscard]] bool endsAt(ByteOffset place) const;
    // Whether it's in a quote or an item.
    [[nodiscard]] bool isInContainer(ByteOffset place) const;
    // What its lines start with there, such as `> `.
    [[nodiscard]] std::string prefixAt(ByteOffset place) const;
    // What Return does, where that isn't what it does in the code: a paragraph above the block from its start, and
    // below something in it from where that ends.
    [[nodiscard]] std::optional<FormattedMarkdown> nextLine(ByteOffset place) const;
    // What Backspace does at the start of a line in a quote or an item, whose own marks aren't part of the code.
    [[nodiscard]] std::optional<FormattedMarkdown> joinedLine(ByteOffset place) const;
    // Whether some changes leave all the HTML that they aren't in as it is.
    [[nodiscard]] bool keepsTheRest(const std::vector<TextChange>& changes) const;
    // Whether a change is to one of the lines around a file's settings, apart from a new line between the two.
    [[nodiscard]] bool breaksSettings(ByteRange range, std::string_view with) const;

private:
    [[nodiscard]] const markdown::WrittenBlock* blockAt(ByteOffset place) const;
    [[nodiscard]] std::optional<ByteRange> settings() const;
    [[nodiscard]] std::vector<std::string_view> htmlWithout(const std::vector<TextChange>& changes) const;

    std::vector<markdown::WrittenBlock> blocks_;
};

// Typing `-->` where it's already there goes over it.
bool isOverCommentEnd(std::string_view before, std::string_view after, std::string_view typed);
// Whether a comment starts once this is typed, which then needs an end.
bool startsComment(std::string_view before, std::string_view after, std::string_view typed);

} // namespace transom
