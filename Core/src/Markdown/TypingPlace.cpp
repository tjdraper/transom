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

// Whether a place is between marks that have nothing in them yet, such as the middle of `****`, or a link's brackets.
// `above` is the text before the line.
bool isBetweenMarks(std::string_view above, std::string_view before, std::string_view after) {
    if (before.ends_with('[') && !before.ends_with("![") && !before.ends_with("\\[") && after.starts_with("](")) {
        return true;
    }
    const char mark = before.empty() ? ' ' : before.back();
    if (std::string_view("*_~`").find(mark) == std::string_view::npos) {
        return false;
    }
    const std::size_t start = before.find_last_not_of(mark) + 1;
    const std::size_t end = std::min(after.find_first_not_of(mark), after.size());
    // A line of three or more is the fence of a block of code. Only `~~~~` can also be what goes around text.
    const bool isAroundText = mark == '~' && end == 2 &&
                              after.find_first_not_of(kSpaces, end) == std::string_view::npos &&
                              above.find("~~~") == std::string_view::npos;
    const bool isFence = (mark == '`' || mark == '~') && !isAroundText && before.size() - start + end >= 3;
    if (isFence && hasOnlyMarks(before.substr(0, start))) {
        return false;
    }
    const auto isBlank = [](std::string_view text) {
        return text.empty() || kSpaces.find(text) != std::string_view::npos;
    };
    return before.size() - start == end && isBlank(before.substr(0, start).substr(start == 0 ? 0 : start - 1)) &&
           isBlank(after.substr(end, 1));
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
    const std::string_view before = text.substr(start, place - start);
    const std::string_view after = text.substr(place, end - place);
    const bool isEmptyLine = after.find_first_not_of(kSpaces) == std::string_view::npos && hasOnlyMarks(before);
    if (!isEmptyLine && !isBetweenMarks(text.substr(0, start), before, after)) {
        return std::nullopt;
    }
    // In front of some of a line's only spaces, it would be out of the item that they put the line in.
    const bool isBeforeSpaces = isEmptyLine && before.find_first_not_of(kSpaces) == std::string_view::npos;
    const std::size_t inserted = isBeforeSpaces ? end : place;
    std::string with(text);
    with.insert(inserted, kStandIn);
    return TypingPlace(std::move(with), {static_cast<std::int64_t>(inserted)});
}

ByteOffset TypingPlace::original(ByteOffset offset) const {
    return offset <= cursor_ ? offset : std::max(cursor_, offset - static_cast<std::int64_t>(kStandIn.size()));
}

} // namespace transom::markdown
