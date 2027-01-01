#include "YamlLists.h"

#include <algorithm>
#include <cstddef>

namespace transom {

namespace {

std::string_view withoutSpaces(std::string_view text) {
    const std::size_t first = text.find_first_not_of(" \t");
    return first == std::string_view::npos ? std::string_view()
                                           : text.substr(first, text.find_last_not_of(" \t") + 1 - first);
}

// How long the string or the brackets that a value starts with are, and nothing when they aren't closed.
std::optional<std::size_t> enclosedLength(std::string_view value) {
    char quote = '\0';
    int depth = 0;
    for (std::size_t at = 0; at < value.size(); ++at) {
        const char character = value[at];
        if (quote != '\0') {
            if (quote == '"' && character == '\\') {
                ++at;
            } else if (character == quote) {
                quote = '\0';
            }
        } else if (character == '"' || character == '\'') {
            quote = character;
        } else if (character == '[' || character == '{') {
            ++depth;
        } else if (character == ']' || character == '}') {
            --depth;
        }
        if (quote == '\0' && depth <= 0) {
            return at + 1;
        }
    }
    return std::nullopt;
}

bool isEnclosed(std::string_view value) {
    return !value.empty() && std::string_view("\"'[{").find(value.front()) != std::string_view::npos;
}

std::string_view withoutComment(std::string_view text) {
    return text.starts_with('#') ? std::string_view() : withoutSpaces(text.substr(0, text.find(" #")));
}

// Where a key's colon is, if the text starts with a key.
std::size_t colonAfterKey(std::string_view text, std::size_t from) {
    std::size_t colon = text.find(':', from);
    while (colon != std::string_view::npos && colon + 1 < text.size() && text[colon + 1] != ' ') {
        colon = text.find(':', colon + 1);
    }
    return colon;
}

} // namespace

std::optional<YamlNewline> newlineInYamlList(std::string_view before, bool isAtEnd, int step) {
    std::size_t dash = 0;
    std::size_t content = 0;
    while (before.substr(content).starts_with("- ")) {
        dash = content;
        content = std::min(before.find_first_not_of(' ', content + 1), before.size());
    }
    if (content == 0) {
        return std::nullopt;
    }
    const YamlNewline nextItem{.start = std::string(dash, ' ') + std::string(before.substr(dash, content - dash))};
    const std::string_view text = before.substr(content);
    if (text.empty()) {
        return isAtEnd ? YamlNewline{.start = std::string(before.substr(0, dash)), .endsList = true} : nextItem;
    }
    std::size_t afterEnclosed = 0;
    if (isEnclosed(text)) {
        const std::optional<std::size_t> length = enclosedLength(text);
        if (!length) {
            return std::nullopt;
        }
        afterEnclosed = *length;
    }
    const std::string_view rest = withoutComment(text.substr(afterEnclosed));
    const std::size_t colon = colonAfterKey(rest, 0);
    const bool isKey = colon != std::string_view::npos && (afterEnclosed == 0 || colon == 0);
    const std::string_view value = isKey ? withoutSpaces(rest.substr(colon + 1)) : rest;
    if (isKey && isEnclosed(value) && !enclosedLength(value)) {
        return std::nullopt;
    }
    const bool isBlockText = value.starts_with('|') || value.starts_with('>');
    if (isKey) {
        // Another key of the same item lines up with this one, and what belongs to this one goes further in.
        const std::size_t further = value.empty() || isBlockText ? static_cast<std::size_t>(std::max(step, 1)) : 0;
        return YamlNewline{.start = std::string(content + further, ' ')};
    }
    return isBlockText ? YamlNewline{.start = std::string(content, ' ')} : nextItem;
}

} // namespace transom
