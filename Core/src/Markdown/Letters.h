#pragma once

#include <cstddef>
#include <string>
#include <string_view>

namespace transom::markdown {

inline bool isSpaceOrTab(char character) {
    return character == ' ' || character == '\t';
}
// As HTML and CommonMark count it, which is only these.
inline bool isSpace(char character) {
    return isSpaceOrTab(character) || character == '\n' || character == '\r' || character == '\f' || character == '\v';
}
inline bool isDigit(char character) {
    return character >= '0' && character <= '9';
}
inline bool isLetter(char character) {
    return (character >= 'a' && character <= 'z') || (character >= 'A' && character <= 'Z');
}
inline bool isLetterOrDigit(char character) {
    return isLetter(character) || isDigit(character);
}
inline char lowered(char character) {
    return character >= 'A' && character <= 'Z' ? static_cast<char>(character - 'A' + 'a') : character;
}
inline bool isAsciiPunctuation(char character) {
    return character > ' ' && character < '\x7F' && !isLetterOrDigit(character);
}

inline bool isBlank(std::string_view text) {
    return text.find_first_not_of(" \t\n\r\f\v") == std::string_view::npos;
}
std::string_view trimmed(std::string_view text);
std::string lowered(std::string_view text);
bool startsWithIgnoringCase(std::string_view text, std::string_view start);

// Punctuation and symbols of any script.
bool isPunctuation(char32_t character);
bool isUnicodeSpace(char32_t character);

// Text whose `\*` and `&amp;` are what they stand for.
std::string unescaped(std::string_view text);
// The same, but for its entities only, as in HTML.
std::string unescapedEntities(std::string_view text);
// The same for any two ways of writing a link's label that count as one.
std::string normalizedLabel(std::string_view label);
// What GitHub calls a heading, for a link to go to.
std::string headingAnchor(std::string_view heading);

} // namespace transom::markdown
