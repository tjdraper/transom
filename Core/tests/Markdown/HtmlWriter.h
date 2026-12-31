#pragma once

#include "../../src/Markdown/Tree.h"

#include <string>

namespace transom::checks {

// A tree as the HTML that CommonMark's and GitHub's examples have, for comparing with them. GitHub shows some
// tags as text.
std::string htmlOf(const markdown::Tree& tree, bool filtersTags);

} // namespace transom::checks
