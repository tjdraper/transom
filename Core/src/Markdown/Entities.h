#pragma once

#include <cstddef>
#include <optional>
#include <string>
#include <string_view>

namespace transom::markdown {

struct EntityFound {
    std::string text;
    // How many bytes it's written with.
    std::size_t length = 0;
};

// What `&amp;` or `&#38;` stands for, when the text starts with one.
std::optional<EntityFound> entityAt(std::string_view text);

} // namespace transom::markdown
