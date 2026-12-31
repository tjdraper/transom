#include "Letters.h"

#include "Entities.h"
#include "TransomCore/Characters.h"

#include <re2/re2.h>

#include <algorithm>
#include <iterator>

namespace transom::markdown {

namespace {

template <typename Take> void eachCharacter(std::string_view text, const Take& take) {
    for (std::size_t offset = 0; offset < text.size();) {
        const DecodedCharacter decoded =
            decodeUtf8(text.data() + offset, static_cast<std::int64_t>(text.size() - offset));
        take(decoded.character);
        offset += static_cast<std::size_t>(std::max(decoded.bytes, 1));
    }
}

std::string unescape(std::string_view text, bool hasBackslashes) {
    std::string result;
    for (std::size_t offset = 0; offset < text.size();) {
        if (hasBackslashes && text[offset] == '\\' && offset + 1 < text.size() &&
            isAsciiPunctuation(text[offset + 1])) {
            result += text[offset + 1];
            offset += 2;
            continue;
        }
        if (text[offset] == '&') {
            if (const auto entity = entityAt(text.substr(offset))) {
                result += entity->text;
                offset += entity->length;
                continue;
            }
        }
        result += text[offset++];
    }
    return result;
}

} // namespace

std::string_view trimmed(std::string_view text) {
    constexpr std::string_view kSpaces = " \t\n\r\f\v";
    const std::size_t start = text.find_first_not_of(kSpaces);
    if (start == std::string_view::npos) {
        return {};
    }
    return text.substr(start, text.find_last_not_of(kSpaces) - start + 1);
}

std::string lowered(std::string_view text) {
    std::string result;
    std::ranges::transform(text, std::back_inserter(result), [](char character) { return lowered(character); });
    return result;
}

bool startsWithIgnoringCase(std::string_view text, std::string_view start) {
    return text.size() >= start.size() &&
           std::ranges::equal(
               text.substr(0, start.size()), start, {}, [](char character) { return lowered(character); },
               [](char character) { return lowered(character); });
}

bool isPunctuation(char32_t character) {
    if (character < 0x80) {
        return isAsciiPunctuation(static_cast<char>(character));
    }
    static const re2::RE2 pattern("[\\p{P}\\p{S}]");
    std::string text;
    appendUtf8(text, character);
    return re2::RE2::FullMatch(text, pattern);
}

bool isUnicodeSpace(char32_t character) {
    return (character < 0x80 && isSpace(static_cast<char>(character))) || character == 0xA0 || character == 0x1680 ||
           (character >= 0x2000 && character <= 0x200A) || character == 0x202F || character == 0x205F ||
           character == 0x3000;
}

std::string unescaped(std::string_view text) {
    return unescape(text, true);
}

std::string unescapedEntities(std::string_view text) {
    return unescape(text, false);
}

std::string normalizedLabel(std::string_view label) {
    std::string result;
    bool isAfterSpace = false;
    eachCharacter(trimmed(label), [&](char32_t character) {
        if (character < 0x80 && isSpace(static_cast<char>(character))) {
            isAfterSpace = true;
            return;
        }
        if (isAfterSpace) {
            result += ' ';
            isAfterSpace = false;
        }
        constexpr char32_t kSharpS = 0xDF;
        constexpr char32_t kCapitalSharpS = 0x1E9E;
        if (character == kSharpS || character == kCapitalSharpS) {
            result += "ss";
        } else {
            // Both ways, since some letters have two small forms, such as a sigma at the end of a word.
            appendUtf8(result, transom::lowercase(transom::uppercase(character)));
        }
    });
    return result;
}

std::string headingAnchor(std::string_view heading) {
    std::string result;
    eachCharacter(trimmed(heading), [&](char32_t character) {
        if (character == U' ') {
            result += '-';
        } else if (character == U'-' || character == U'_' || !(isPunctuation(character) || isUnicodeSpace(character))) {
            appendUtf8(result, transom::lowercase(character));
        }
    });
    return result;
}

} // namespace transom::markdown
