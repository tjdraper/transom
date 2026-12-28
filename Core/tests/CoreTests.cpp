#include "TransomCore/Rope.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <random>
#include <source_location>
#include <string>
#include <string_view>

using namespace transom;

namespace {

int failures = 0;

void check(bool condition, std::string_view what, const std::source_location& where = std::source_location::current()) {
    if (!condition) {
        ++failures;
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

void checkPositions(const Rope& rope, std::string_view expected, std::size_t probe) {
    const std::string_view prefix = expected.substr(0, probe);
    const TextMetrics metrics = TextMetrics::measure(prefix);
    const ByteOffset offset = byteOffset(probe);
    const LineIndex line = rope.line(offset);
    check(rope.utf16(offset).value == metrics.utf16Units, "UTF-16 offset of a byte offset");
    check(rope.byte({metrics.utf16Units}) == offset, "byte offset of a UTF-16 offset");
    check(line.value == metrics.newlines, "line of a byte offset");

    const std::size_t before = prefix.rfind('\n');
    const std::size_t after = expected.find('\n', probe);
    check(rope.lineStart(line) == byteOffset(before == std::string_view::npos ? 0 : before + 1), "start of a line");
    check(rope.lineEnd(line) == byteOffset(after == std::string_view::npos ? expected.size() : after), "end of a line");
}

void testEditsMatchAString() {
    // The same edits on every run, so a failure can be found again.
    std::mt19937 random(1); // NOLINT(bugprone-random-generator-seed)
    std::string expected = randomText(random, 6000);
    Rope rope = Rope::fromText(expected);
    for (int step = 0; step < 3000; ++step) {
        const std::size_t longest = step % 50 == 0 ? 9000 : 12;
        const std::size_t start = characterStart(expected, random() % (expected.size() + 1));
        const std::size_t end =
            std::max(start, characterStart(expected, std::min(start + (random() % (longest + 1)), expected.size())));
        const ByteRange range{.start = byteOffset(start), .end = byteOffset(end)};
        const std::string inserted = randomText(random, step % 50 == 1 ? 4000 : 4);
        const Rope before = rope;
        const std::string old = expected;

        check(rope.slice(range).string() == expected.substr(start, end - start), "slice");
        rope = rope.replacing(range, Rope::fromText(inserted));
        expected.replace(start, end - start, inserted);

        check(rope.string() == expected, "text after an edit");
        check(before.string() == old, "the version before an edit is unchanged");
        checkPositions(rope, expected, characterStart(expected, random() % (expected.size() + 1)));
    }
}

void testEveryByteIsKept() {
    std::string everyByte;
    for (int byte = 0; byte < 256; ++byte) {
        everyByte.push_back(static_cast<char>(byte));
    }
    std::string large;
    while (large.size() < (std::size_t{5} << 20U)) {
        large += everyByte;
    }
    check(Rope::fromText(large).string() == large, "a large text that isn't UTF-8");
    check(Rope::fromText("\xEF\xBB\xBFone\r\ntwo\n").string() == "\xEF\xBB\xBFone\r\ntwo\n",
          "a byte order mark and mixed line endings");
}

void testRangesPastTheTextAreCut() {
    const Rope rope = Rope::fromText("one\ntwo");
    const Rope insert = Rope::fromText("!");
    check(rope.string({.start = {-5}, .end = {3}}) == "one", "a start before the text");
    check(rope.string({.start = {4}, .end = {99}}) == "two", "an end after the text");
    check(rope.string({.start = {5}, .end = {2}}).empty(), "an end before the start");
    check(rope.slice({.start = {50}, .end = {99}}).string().empty(), "a slice after the text");
    check(rope.replacing({.start = {50}, .end = {99}}, insert).string() == "one\ntwo!", "an edit after the text");
    check(rope.replacing({.start = {-9}, .end = {-3}}, insert).string() == "!one\ntwo", "an edit before the text");
}

void testAnEmptyText() {
    const Rope empty;
    check(empty.lineCount() == 1, "an empty text has one line");
    check(empty.endOffset() == ByteOffset{0}, "the end of an empty text");
    check(empty.utf16({0}) == Utf16Offset{0}, "the UTF-16 offset in an empty text");
    check(empty.lineEnd({0}) == ByteOffset{0}, "the end of an empty text's line");
    check(empty.replacing({}, Rope::fromText("text")).string() == "text", "typing into an empty text");
    check(Rope::fromText("text").replacing({.start = {0}, .end = {4}}, empty).string().empty(), "deleting everything");
}

} // namespace

int main() {
    testEditsMatchAString();
    testEveryByteIsKept();
    testRangesPastTheTextAreCut();
    testAnEmptyText();
    if (failures > 0) {
        std::fprintf(stderr, "%d checks failed\n", failures);
        return 1;
    }
    std::puts("All core tests passed");
    return 0;
}
