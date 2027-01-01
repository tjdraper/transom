#pragma once

#include "Tree.h"

#include <cstddef>
#include <string>
#include <string_view>

namespace transom::markdown {

// Where a line's own text starts, after the marks and spaces of the quotes and items that it's in. A tab can go past
// that, and is then replaced: `before` is what's missing in front, and `after` what the tab had left.
struct ContainerPlace {
    std::size_t start = 0;
    std::size_t end = 0;
    std::string before;
    std::string after;
};

struct LineBounds {
    std::size_t start = 0;
    // Before its line break.
    std::size_t end = 0;
};

LineBounds lineBoundsAt(std::string_view text, std::size_t offset);

// Where an item's `-` or `1.` ends.
std::size_t markerEnd(std::string_view text, const Node& item);

// The quotes, items, and footnotes that something is in, itself included, from the outermost.
std::vector<NodeId> containersOf(const Tree& tree, NodeId id);

// `more` is how many columns to go past that.
ContainerPlace placeInside(std::string_view text, const Tree& tree, LineBounds line, NodeId container, int more = 0);

} // namespace transom::markdown
