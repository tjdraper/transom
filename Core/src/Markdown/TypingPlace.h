#pragma once

#include "TransomCore/Positions.h"

#include <optional>
#include <string>
#include <string_view>

namespace transom::markdown {

// Whether a line that starts with this has an item's marker right before what comes next.
bool endsWithMarker(std::string_view lineStart);

// Text that's read as if something was typed at the cursor, when that's on a line with nothing but marks. Markdown
// gives such a line no place, or takes it for something else: an empty `- ` right below a paragraph makes that a
// heading. The same goes for a place between marks with nothing in them, which are only text, or a rule.
class TypingPlace {
public:
    // Nothing when the text can be read as it is.
    static std::optional<TypingPlace> of(std::string_view text, ByteOffset cursor);

    [[nodiscard]] const std::string& text() const { return text_; }
    // In front of spaces with nothing after them, it's at their end.
    [[nodiscard]] ByteOffset cursor() const { return cursor_; }
    // Where a place in it is in the text as it was.
    [[nodiscard]] ByteOffset original(ByteOffset offset) const;
    [[nodiscard]] ByteRange original(ByteRange range) const {
        return {.start = original(range.start), .end = original(range.end)};
    }

    // Stands for what isn't typed yet. No font has anything for it, and it means nothing in Markdown.
    static constexpr std::string_view kStandIn = "\uE000";

private:
    TypingPlace(std::string text, ByteOffset cursor) : text_(std::move(text)), cursor_(cursor) {}

    std::string text_;
    ByteOffset cursor_;
};

} // namespace transom::markdown
