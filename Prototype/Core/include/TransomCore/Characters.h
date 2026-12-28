#pragma once

#include "TransomCore/Rope.h"

#include <cstdint>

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

// Approximate grapheme clusters: combining marks, emoji sequences, flags, and CRLF.
ByteOffset nextCharacterBoundary(const Rope& text, ByteOffset offset);
ByteOffset previousCharacterBoundary(const Rope& text, ByteOffset offset);
ByteOffset nextWordBoundary(const Rope& text, ByteOffset offset);
ByteOffset previousWordBoundary(const Rope& text, ByteOffset offset);

} // namespace transom
