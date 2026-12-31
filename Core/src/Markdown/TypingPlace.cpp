#include "TypingPlace.h"

#include <algorithm>
#include <cstddef>

namespace transom::markdown {

namespace {

constexpr std::string_view kSpaces = " \t";

void skip(std::string_view& text, std::string_view characters) {
    text.remove_prefix(std::min(text.find_first_not_of(characters), text.size()));
}

// How long an item's marker is at the start of a line's text, or 0.
std::size_t markerLength(std::string_view text) {
    const std::size_t digits = std::min(text.find_first_not_of("0123456789"), text.size());
    const std::string_view after = text.substr(digits);
    const bool isMarker = !after.empty() && (digits > 0 ? after[0] == '.' || after[0] == ')'
                                                        : after[0] == '-' || after[0] == '*' || after[0] == '+');
    return isMarker && after.size() > 1 && kSpaces.find(after[1]) != std::string_view::npos ? digits + 1 : 0;
}

bool hasOnlyMarks(std::string_view text) {
    bool isInItem = false;
    while (true) {
        skip(text, isInItem ? " \t" : " \t>");
        if (text.empty() || (isInItem && (text == "[ ] " || text == "[x] " || text == "[X] "))) {
            return true;
        }
        if (isInItem && text.front() == '>') {
            isInItem = false;
            continue;
        }
        const std::size_t length = markerLength(text);
        if (length == 0) {
            return false;
        }
        text.remove_prefix(length);
        isInItem = true;
    }
}

} // namespace

bool endsWithMarker(std::string_view lineStart) {
    const std::size_t last = lineStart.find_last_not_of(kSpaces);
    return last != std::string_view::npos && last + 1 < lineStart.size() && lineStart[last] != '>' &&
           lineStart[last] != ']' && hasOnlyMarks(lineStart);
}

std::optional<TypingPlace> TypingPlace::of(std::string_view text, ByteOffset cursor) {
    const std::size_t place = std::min(static_cast<std::size_t>(cursor.value), text.size());
    const std::size_t newline = text.substr(0, place).rfind('\n');
    const std::size_t start = newline == std::string_view::npos ? 0 : newline + 1;
    const std::size_t end = std::min(text.find_first_of("\r\n", place), text.size());
    if (text.substr(place, end - place).find_first_not_of(kSpaces) != std::string_view::npos ||
        !hasOnlyMarks(text.substr(start, place - start))) {
        return std::nullopt;
    }
    std::string with(text);
    with.insert(place, kStandIn);
    return TypingPlace(std::move(with), cursor);
}

ByteOffset TypingPlace::original(ByteOffset offset) const {
    return offset <= cursor_ ? offset : std::max(cursor_, offset - static_cast<std::int64_t>(kStandIn.size()));
}

} // namespace transom::markdown
