#pragma once

#include <optional>
#include <string>
#include <string_view>

namespace transom {

// What a new line in a YAML list starts with.
struct YamlNewline {
    // Spaces after the line's own indentation, and the next item's dash if it has one.
    std::string start;
    // Whether the item has nothing in it, so its dash goes away in place of starting a line.
    bool endsList = false;
};

// For a line that starts with an item's dash, given without its indentation and only up to the cursor. Nothing when
// the cursor is inside a string or brackets, where another dash would be part of the value.
std::optional<YamlNewline> newlineInYamlList(std::string_view before, bool isAtEnd, int step);

} // namespace transom
