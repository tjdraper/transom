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

// What differs between some lines of two texts, in order, with at least one line that's the same between any two. A
// last line with no newline is the same as one that has it, so text added after it is all that shows.
[[nodiscard]] std::vector<LineChange> compareLines(const Rope& before, LineRange beforeLines, const Rope& after,
                                                   LineRange afterLines);

// What to replace in a text, and with which bytes of the one before, for a change's lines to be as they were.
struct ChangedBytes {
    ByteRange now;
    ByteRange before;
};
// The line in front of the change can have its newline in one of the texts only, and then that's part of it.
[[nodiscard]] ChangedBytes changedBytes(const Rope& before, const Rope& text, const LineChange& change);

} // namespace transom
