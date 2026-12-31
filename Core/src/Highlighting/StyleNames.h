#pragma once

#include "TransomCore/Styles.h"

#include <optional>
#include <string_view>

namespace transom {

// The style that a query or a theme names.
std::optional<StyleId> styleNamed(std::string_view name);

} // namespace transom
