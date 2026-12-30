#pragma once

#include "TransomCore/Comparing.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"

#include <cstdint>
#include <vector>

namespace transom {

// How many lines a text has when each ends with its newline, so there's none after the last one.
[[nodiscard]] std::int64_t endedLineCount(const Rope& text);
// The bytes of such lines, with their newlines.
[[nodiscard]] ByteRange bytesOf(const Rope& text, LineRange lines);

// What differs between some lines of two texts, in order, with at least one line that's the same between any two.
// Making every change to the first gives the second, byte for byte.
[[nodiscard]] std::vector<LineChange> compareLines(const Rope& before, LineRange beforeLines, const Rope& after,
                                                   LineRange afterLines);

} // namespace transom
