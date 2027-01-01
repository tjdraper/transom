#include "Checks.h"
#include "SampleChecks.h"
#include "TransomCore/Rope.h"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <random>
#include <string>
#include <string_view>
#include <vector>

using namespace transom;
using namespace transom::checks;

namespace {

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

void testComparing() {
    // The same texts on every run, so a failure can be found again.
    std::mt19937 random(4); // NOLINT(bugprone-random-generator-seed)
    for (int step = 0; step < 300; ++step) {
        std::string text = randomText(random, 4000);
        const Rope one = Rope::fromText(text);
        const ByteRange range = randomRange(random, text, 20);
        const std::string inserted = randomText(random, 3);
        const Rope edited = one.replacing(range, Rope::fromText(inserted));
        std::string other = text;
        other.replace(static_cast<std::size_t>(range.start.value), static_cast<std::size_t>(range.length()), inserted);
        const auto start = std::ranges::mismatch(text, other).in1 - text.begin();
        const auto end =
            std::ranges::mismatch(text.rbegin(), text.rend(), other.rbegin(), other.rend()).in1 - text.rbegin();
        for (const Rope& next : {edited, Rope::fromText(other)}) {
            check(Rope::sameStart(one, next) == start, "what's the same from the start");
            check(Rope::sameEnd(one, next) == end, "what's the same from the end");
        }
        std::int64_t longest = 0;
        for (std::int64_t line = 0; line < edited.lineCount(); ++line) {
            longest = std::max(longest, edited.lineEnd({line}) - edited.lineStart({line}));
        }
        check(edited.longestLine() == longest, "the longest line");
    }
}

} // namespace

// Usage: CoreTests [samples [language] | update [language] | show file | markdown file]
int main(int count, char** values) {
    const std::vector<std::string> arguments(values + 1, values + count);
    const std::string command = arguments.empty() ? "" : arguments[0];
    const std::string argument = arguments.size() > 1 ? arguments[1] : "";
    if (command == "show") {
        std::fputs(samples::described(argument).c_str(), stdout);
        return 0;
    }
    if (command == "update") {
        samples::update(argument);
        return 0;
    }
    if (command == "markdown") {
        std::ifstream file(argument, std::ios::binary);
        const std::string text{std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};
        std::fputs(describedMarkdown(text).c_str(), stdout);
        return 0;
    }
    if (command.empty()) {
        testEditsMatchAString();
        testEveryByteIsKept();
        testRangesPastTheTextAreCut();
        testAnEmptyText();
        testComparing();
        testArriving();
        testLineChanges();
        testConflicts();
        testDocuments();
        testEditing();
        testEditorConfig();
        testFinding();
        testFolding();
        testHighlighting();
        testMarkdown();
        testMarkdownCursors();
        testMarkdownFormats();
        testMarkdownKeys();
        testMarkdownWritten();
        testNameQueries();
        testThemes();
    }
    const int failed = failureCount() + samples::check(argument) + samples::checkEdits(argument);
    if (failed > 0) {
        std::fprintf(stderr, "%d checks failed\n", failed);
        return 1;
    }
    std::puts("All core tests passed");
    return 0;
}
