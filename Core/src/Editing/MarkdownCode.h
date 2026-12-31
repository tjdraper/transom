#pragma once

#include "MarkdownEdits.h"
#include "MarkdownText.h"
#include "TransomCore/Positions.h"

#include <cstddef>
#include <optional>
#include <string>
#include <string_view>

namespace transom {

// The blocks of code in a Markdown file that have fences, and what typing, Return, Tab, and Backspace do in one. Its
// fences stay a pair: no change to the text or to the language lets the file below become part of the code. Nothing is
// returned for a change that would.
class MarkdownCode : public MarkdownText {
public:
    MarkdownCode(std::string_view text, bool usesTabs, std::string_view lineBreak)
        : MarkdownText(text, usesTabs, lineBreak) {}

    [[nodiscard]] bool hasFencesAt(ByteOffset place) const { return fencesAt(offsetOf(place)).has_value(); }
    // Text in place of some of a block's, or of its language.
    [[nodiscard]] std::optional<FormattedMarkdown> replaced(ByteRange range, std::string_view with) const;
    // What Return does: a new line in the code, or a paragraph above the first fence or below the last.
    [[nodiscard]] std::optional<FormattedMarkdown> nextLine(ByteRange range) const;
    // What Backspace does, when it isn't to remove the character before the cursor. That's told by `isPlain`.
    [[nodiscard]] std::optional<FormattedMarkdown> removedBackward(ByteOffset offset, int columns, bool& isPlain) const;
    // The empty line below the last fence, when that and the end of its line are the last things in the file.
    [[nodiscard]] std::optional<FormattedMarkdown> below(ByteOffset place) const;
    // Tab, or ⇧Tab.
    [[nodiscard]] std::optional<FormattedMarkdown> indented(ByteRange range, bool isOut, int columns) const;
    // What ends a block that's started by typing the last character of a fence. Empty when nothing has to.
    [[nodiscard]] static std::string ending(std::string_view text, ByteOffset place, std::string_view typed,
                                            std::string_view lineBreak);

private:
    struct Fences {
        NodeId id = markdown::kNoNode;
        // The first fence, and where the language starts and ends.
        std::size_t opening = 0;
        std::size_t info = 0;
        std::size_t infoEnd = 0;
        // The last one, or the end of the file.
        std::size_t closing = 0;
        std::size_t end = 0;
        bool isClosed = false;
        // What each line of code starts with, such as `> `.
        std::string prefix;
    };

    [[nodiscard]] std::optional<Fences> fencesAt(std::size_t place) const;
    // Where a line's code starts, after the quotes and items that it's in.
    [[nodiscard]] std::size_t codeStart(const Fences& fences, const Line& line) const;
    [[nodiscard]] std::string withPrefixes(const Fences& fences, std::string_view text) const;
    [[nodiscard]] std::optional<FormattedMarkdown> replacedCode(const Fences& fences, std::size_t start,
                                                                std::size_t end, const std::string& with) const;
    [[nodiscard]] std::optional<FormattedMarkdown> replacedFence(const Fences& fences, std::size_t start,
                                                                 std::size_t end, std::string_view with) const;
    [[nodiscard]] bool isOneFence(const Fences& fences, std::string_view text) const;
    [[nodiscard]] bool isApartWithout(const Fences& fences, const FormattedMarkdown& change) const;
    // Whether the block is still there with both of its fences, and all others as they were.
    [[nodiscard]] bool keepsFences(const Fences& fences, const FormattedMarkdown& change) const;
};

} // namespace transom
