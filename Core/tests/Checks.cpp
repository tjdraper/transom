#include "Checks.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>

namespace transom::checks {

namespace {

int& failures() {
    static int count = 0;
    return count;
}

} // namespace

int failureCount() {
    return failures();
}

void check(bool condition, std::string_view what, const std::source_location& where) {
    if (!condition) {
        ++failures();
        std::fprintf(stderr, "FAILED line %u: %.*s\n", static_cast<unsigned>(where.line()),
                     static_cast<int>(what.size()), what.data());
    }
}

std::string randomText(std::mt19937& random, unsigned maximumPieces) {
    static constexpr std::array<std::string_view, 15> kPieces = {
        "a", "word", " ", "\t", "\n", "\r\n", "$name", "->", "{", "}", "é", "日本語", "👩‍👩‍👧", "🇯🇵", "ｗ"};
    std::string text;
    const unsigned count = random() % (maximumPieces + 1);
    for (unsigned index = 0; index < count; ++index) {
        text += kPieces.at(random() % kPieces.size());
    }
    return text;
}

std::size_t characterStart(std::string_view text, std::size_t offset) {
    while (offset > 0 && offset < text.size() && (static_cast<unsigned char>(text[offset]) & 0xC0U) == 0x80U) {
        --offset;
    }
    return offset;
}

ByteOffset byteOffset(std::size_t offset) {
    return {static_cast<std::int64_t>(offset)};
}

ByteRange randomRange(std::mt19937& random, std::string_view text, unsigned longest) {
    const std::size_t start = characterStart(text, random() % (text.size() + 1));
    const std::size_t end = characterStart(text, std::min(start + (random() % (longest + 1)), text.size()));
    return {.start = byteOffset(start), .end = byteOffset(std::max(start, end))};
}

} // namespace transom::checks
