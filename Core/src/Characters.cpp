#include "TransomCore/Characters.h"

#include <algorithm>

namespace transom {

namespace {

constexpr char32_t kReplacement = 0xFFFD;
constexpr char32_t kZeroWidthJoiner = 0x200D;

bool isBetween(char32_t character, char32_t first, char32_t last) {
    return character >= first && character <= last;
}
bool isRegionalIndicator(char32_t character) {
    return isBetween(character, 0x1F1E6, 0x1F1FF);
}

} // namespace

DecodedCharacter decodeUtf8(const char* text, std::int64_t available) {
    if (available <= 0) {
        return {};
    }
    const auto byte = [&](int index) { return static_cast<unsigned char>(text[index]); };
    const auto continues = [&](int index) { return index < available && (byte(index) & 0xC0U) == 0x80U; };
    const auto payload = [&](int index) { return static_cast<char32_t>(byte(index) & 0x3FU); };
    const unsigned char lead = byte(0);
    if (lead < 0x80U) {
        return {.character = lead, .bytes = 1};
    }
    if (lead >= 0xC2U && lead < 0xE0U && continues(1)) {
        return {.character = (static_cast<char32_t>(lead & 0x1FU) << 6U) | payload(1), .bytes = 2};
    }
    if (lead >= 0xE0U && lead < 0xF0U && continues(1) && continues(2)) {
        return {.character = (static_cast<char32_t>(lead & 0x0FU) << 12U) | (payload(1) << 6U) | payload(2),
                .bytes = 3};
    }
    if (lead >= 0xF0U && lead < 0xF5U && continues(1) && continues(2) && continues(3)) {
        return {.character = (static_cast<char32_t>(lead & 0x07U) << 18U) | (payload(1) << 12U) | (payload(2) << 6U) |
                             payload(3),
                .bytes = 4};
    }
    return {.character = kReplacement, .bytes = 1};
}

DecodedCharacter characterAt(const Rope& text, ByteOffset offset) {
    const Rope::Chunk chunk = text.chunk(offset);
    const std::int64_t position = offset - chunk.start;
    return decodeUtf8(chunk.text.data() + position, static_cast<std::int64_t>(chunk.text.size()) - position);
}

DecodedCharacter characterBefore(const Rope& text, ByteOffset offset) {
    if (offset <= ByteOffset{0}) {
        return {};
    }
    const Rope::Chunk chunk = text.chunk(offset - 1);
    const std::int64_t end = offset - chunk.start;
    std::int64_t start = end - 1;
    while (start > 0 && end - start < 4 && (static_cast<unsigned char>(chunk.text[start]) & 0xC0U) == 0x80U) {
        --start;
    }
    const DecodedCharacter decoded = decodeUtf8(chunk.text.data() + start, end - start);
    return decoded.bytes == end - start ? decoded : DecodedCharacter{.character = kReplacement, .bytes = 1};
}

bool isWide(char32_t character) {
    if (character < 0x1100) {
        return false;
    }
    return isBetween(character, 0x1100, 0x115F) || isBetween(character, 0x2E80, 0x303E) ||
           isBetween(character, 0x3041, 0x33FF) || isBetween(character, 0x3400, 0x4DBF) ||
           isBetween(character, 0x4E00, 0x9FFF) || isBetween(character, 0xA000, 0xA4CF) ||
           isBetween(character, 0xAC00, 0xD7A3) || isBetween(character, 0xF900, 0xFAFF) ||
           isBetween(character, 0xFE30, 0xFE6F) || isBetween(character, 0xFF00, 0xFF60) ||
           isBetween(character, 0xFFE0, 0xFFE6) || isBetween(character, 0x1F300, 0x1F64F) ||
           isBetween(character, 0x1F680, 0x1F6FF) || isBetween(character, 0x1F900, 0x1F9FF) ||
           isBetween(character, 0x1FA70, 0x1FAFF) || isBetween(character, 0x20000, 0x3FFFD);
}

bool extendsPrevious(char32_t character) {
    if (character < 0x300) {
        return false;
    }
    return isBetween(character, 0x300, 0x36F) || isBetween(character, 0x483, 0x489) ||
           isBetween(character, 0x591, 0x5BD) || isBetween(character, 0x64B, 0x65F) ||
           isBetween(character, 0x93A, 0x94F) || isBetween(character, 0xE31, 0xE3A) ||
           isBetween(character, 0xE47, 0xE4E) || isBetween(character, 0x1AB0, 0x1AFF) ||
           isBetween(character, 0x1DC0, 0x1DFF) || character == kZeroWidthJoiner ||
           isBetween(character, 0x20D0, 0x20FF) || isBetween(character, 0x3099, 0x309A) ||
           isBetween(character, 0xFE00, 0xFE0F) || isBetween(character, 0xFE20, 0xFE2F) ||
           isBetween(character, 0x1F3FB, 0x1F3FF) || isBetween(character, 0xE0020, 0xE01EF);
}

CharacterClass classify(char32_t character) {
    if (character == '\n' || character == '\r') {
        return CharacterClass::Newline;
    }
    if (character == ' ' || character == '\t' || character == 0xA0 || character == 0x3000) {
        return CharacterClass::Space;
    }
    if (character == '_' || character == '$' || isBetween(character, '0', '9') || isBetween(character, 'a', 'z') ||
        isBetween(character, 'A', 'Z') || character >= 0x80) {
        return isBetween(character, 0x2000, 0x206F) || isBetween(character, 0x3001, 0x303F)
                   ? CharacterClass::Punctuation
                   : CharacterClass::Word;
    }
    return CharacterClass::Punctuation;
}

ByteOffset nextCharacterBoundary(const Rope& text, ByteOffset offset) {
    if (offset >= text.endOffset()) {
        return text.endOffset();
    }
    DecodedCharacter current = characterAt(text, offset);
    offset = offset + current.bytes;
    if (current.character == '\r' && characterAt(text, offset).character == '\n') {
        return offset + 1;
    }
    if (current.character == '\n' || current.character == '\r') {
        return offset;
    }
    if (isRegionalIndicator(current.character)) {
        const DecodedCharacter next = characterAt(text, offset);
        return isRegionalIndicator(next.character) ? offset + next.bytes : offset;
    }
    while (offset < text.endOffset()) {
        const DecodedCharacter next = characterAt(text, offset);
        const bool joined = current.character == kZeroWidthJoiner && next.character >= 0x2190;
        if (!extendsPrevious(next.character) && !joined) {
            break;
        }
        offset = offset + next.bytes;
        current = next;
    }
    return offset;
}

ByteOffset previousCharacterBoundary(const Rope& text, ByteOffset offset) {
    if (offset <= ByteOffset{0}) {
        return {0};
    }
    DecodedCharacter current = characterBefore(text, offset);
    offset = offset - current.bytes;
    if (current.character == '\n' && characterBefore(text, offset).character == '\r') {
        return offset - 1;
    }
    if (isRegionalIndicator(current.character)) {
        std::int64_t indicators = 0;
        for (ByteOffset probe = offset; isRegionalIndicator(characterBefore(text, probe).character);
             probe = probe - 4) {
            ++indicators;
        }
        return indicators % 2 == 1 ? offset - 4 : offset;
    }
    while (offset > ByteOffset{0}) {
        const DecodedCharacter before = characterBefore(text, offset);
        const bool joined = before.character == kZeroWidthJoiner && current.character >= 0x2190;
        if ((!extendsPrevious(current.character) && !joined) || classify(before.character) == CharacterClass::Newline) {
            break;
        }
        offset = offset - before.bytes;
        current = before;
    }
    return offset;
}

ByteOffset nextWordBoundary(const Rope& text, ByteOffset offset) {
    const auto classAt = [&](ByteOffset position) { return classify(characterAt(text, position).character); };
    while (offset < text.endOffset() && classAt(offset) == CharacterClass::Space) {
        offset = nextCharacterBoundary(text, offset);
    }
    if (offset >= text.endOffset()) {
        return offset;
    }
    const CharacterClass kind = classAt(offset);
    offset = nextCharacterBoundary(text, offset);
    while (kind != CharacterClass::Newline && offset < text.endOffset() && classAt(offset) == kind) {
        offset = nextCharacterBoundary(text, offset);
    }
    return offset;
}

ByteOffset previousWordBoundary(const Rope& text, ByteOffset offset) {
    const auto classBefore = [&](ByteOffset position) {
        return classify(characterAt(text, previousCharacterBoundary(text, position)).character);
    };
    while (offset > ByteOffset{0} && classBefore(offset) == CharacterClass::Space) {
        offset = previousCharacterBoundary(text, offset);
    }
    if (offset <= ByteOffset{0}) {
        return offset;
    }
    const CharacterClass kind = classBefore(offset);
    offset = previousCharacterBoundary(text, offset);
    while (kind != CharacterClass::Newline && offset > ByteOffset{0} && classBefore(offset) == kind) {
        offset = previousCharacterBoundary(text, offset);
    }
    return offset;
}

} // namespace transom
