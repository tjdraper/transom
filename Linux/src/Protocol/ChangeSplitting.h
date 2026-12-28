#pragma once

#include "Protocol/MessageFraming.h"
#include "Protocol/TextChanges.h"

namespace protocol {

// Leaves room for the rest of the message.
inline constexpr qsizetype kEditWeightLimit = kMaxMessageSize - (qsizetype{1} * 1024 * 1024);
inline constexpr qsizetype kChangeWeight = 96;
// JSON can write one byte as six, such as \u0000.
inline constexpr qsizetype kByteWeight = 6;

struct SplitChanges {
    Changes first;
    // Made to the text that the first ones make.
    Changes rest;
};

// Cuts off as many changes as one message holds.
SplitChanges splitChanges(const Changes& changes, qsizetype limit);

} // namespace protocol
