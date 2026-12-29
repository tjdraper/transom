#pragma once

#include <string>

namespace transom::samples {

// Highlights each language's sample file in `Languages/`, and compares it with what's expected, in
// `sample.expected` beside it. Says what's wrong on standard error, and returns how many things are.
// `only` is one language's folder, or empty for them all.
int check(const std::string& only);
// The same after hundreds of edits to each sample, which are then undone.
int checkEdits(const std::string& only);
// Writes what's expected again. Read the difference before keeping it.
void update(const std::string& only);
// A file as `sample.expected` would have it.
std::string described(const std::string& path);

} // namespace transom::samples
