#pragma once

#include "TransomCore/Rope.h"

#include <cstdint>
#include <optional>
#include <string>

namespace transom {

struct DecodedCharacter {
    char32_t character = 0;
    int bytes = 0;
};

// Malformed bytes decode as U+FFFD, one byte at a time.
DecodedCharacter decodeUtf8(const char* text, std::int64_t available);
DecodedCharacter characterAt(const Rope& text, ByteOffset offset);
DecodedCharacter characterBefore(const Rope& text, ByteOffset offset);

bool isWide(char32_t character);
bool extendsPrevious(char32_t character);

enum class CharacterClass : std::uint8_t { Space, Newline, Word, Punctuation };
CharacterClass classify(char32_t character);

struct BracketKind {
    char partner = 0;
    bool isOpening = false;
};
// Nothing for a character that isn't `(`, `[`, `{`, or one that closes them.
std::optional<BracketKind> bracketKind(char character);

// For the scripts that have cases and one character for each: Latin, Greek, Cyrillic, and Armenian.
char32_t uppercase(char32_t character);
char32_t lowercase(char32_t character);

void appendUtf8(std::string& text, char32_t character);

// Approximate grapheme clusters: combining marks, emoji sequences, flags, and CRLF.
ByteOffset nextCharacterBoundary(const Rope& text, ByteOffset offset);
ByteOffset previousCharacterBoundary(const Rope& text, ByteOffset offset);
ByteOffset nextWordBoundary(const Rope& text, ByteOffset offset);
ByteOffset previousWordBoundary(const Rope& text, ByteOffset offset);

} // namespace transom
