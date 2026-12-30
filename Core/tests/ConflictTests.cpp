#include "Checks.h"

#include "TransomCore/ConflictComparison.h"

#include <cstdint>
#include <random>
#include <string>
#include <vector>

namespace transom::checks {

namespace {

// The text with what's chosen for each change, made from the last so that places stay right.
std::string made(const ConflictComparison& comparison, const std::vector<ConflictChoice>& choices) {
    Rope text = comparison.mine();
    for (std::int64_t index = comparison.count() - 1; index >= 0; --index) {
        const TextChange change = comparison.textChange(index, choices.at(static_cast<std::size_t>(index)));
        text = text.replacing(change.range, Rope::fromText(change.text));
    }
    return text.string();
}

std::string made(const ConflictComparison& comparison, ConflictChoice choice) {
    return made(comparison, std::vector<ConflictChoice>(static_cast<std::size_t>(comparison.count()), choice));
}

void testChoosingChangeByChange() {
    ConflictComparison comparison(Rope::fromText("top\none\nsame\ntwo\nend\nlast\n"));
    comparison.add({.start = {4}, .end = {17}}, "1\nsame\n2\n");
    comparison.add({.start = {21}, .end = {21}}, "added\n");

    check(comparison.theirs().string() == "top\n1\nsame\n2\nend\nadded\nlast\n", "their whole text");
    check(comparison.count() == 3, "each conflict's changes are apart");
    const ComparedChange second = comparison.change(1);
    check(second.mine.first == LineIndex{3} && second.mine.end == LineIndex{4}, "lines count in the whole text");
    check(comparison.change(2).theirs.first == LineIndex{5}, "on either side");
    check(second.canKeepBoth() && !comparison.change(2).canKeepBoth(), "both needs lines on both sides");
    using enum ConflictChoice;
    check(made(comparison, {Mine, Theirs, Both}) == "top\none\nsame\n2\nend\nadded\nlast\n", "one of each");
    check(made(comparison, Both) == "top\none\n1\nsame\ntwo\n2\nend\nadded\nlast\n", "both, with mine first");
    check(made(comparison, Undecided) == comparison.mine().string(), "nothing chosen changes nothing");
}

void testTheEndOfAText() {
    ConflictComparison newline(Rope::fromText("one\ntwo"));
    newline.add({.start = {4}, .end = {7}}, "two\n");
    check(newline.count() == 1, "only a newline differs");
    check(made(newline, ConflictChoice::Theirs) == "one\ntwo\n", "and can be chosen");

    ConflictComparison joined(Rope::fromText("one\ntwo"));
    joined.add({.start = {4}, .end = {7}}, "2");
    check(made(joined, ConflictChoice::Both) == "one\ntwo\n2", "both are lines of their own");

    ConflictComparison windows(Rope::fromText("one\r\ntwo"));
    windows.add({.start = {5}, .end = {8}}, "2\r\n");
    check(made(windows, ConflictChoice::Both) == "one\r\ntwo\r\n2\r\n", "with the file's own line endings");

    ConflictComparison gone(Rope::fromText("mine\n"));
    gone.add({.start = {0}, .end = {5}}, "");
    check(gone.count() == 1 && made(gone, ConflictChoice::Theirs).empty(), "all of it can go");
}

// However it's compared, all of either side is that side's very text, and both has every line of each.
void testChoicesAreExact() {
    const std::vector<std::string> lines{"a\n", "b\n", "c\n", "\n", "a\r\n", "日本\n"};
    for (unsigned seed = 0; seed < 2000; ++seed) {
        std::mt19937 random(seed);
        const auto block = [&](bool isLast) {
            std::string text;
            for (unsigned count = random() % 6; count > 0; --count) {
                text += lines[random() % lines.size()];
            }
            if (isLast && random() % 2 == 0) {
                text += "end";
            }
            return text;
        };
        std::string mine;
        std::string theirs;
        struct Part {
            ByteRange range;
            std::string other;
        };
        std::vector<Part> parts;
        const unsigned count = 1 + random() % 3;
        for (unsigned index = 0; index < count; ++index) {
            const std::string same = block(false);
            const std::string own = block(index + 1 == count);
            const std::string other = block(index + 1 == count);
            const ByteOffset start = byteOffset(mine.size() + same.size());
            parts.push_back({.range = {.start = start, .end = start + std::ssize(own)}, .other = other});
            mine += same + own;
            theirs += same + other;
        }
        ConflictComparison comparison(Rope::fromText(mine));
        for (const Part& part : parts) {
            comparison.add(part.range, part.other);
        }
        check(comparison.theirs().string() == theirs, "their whole text");
        check(made(comparison, ConflictChoice::Mine) == mine, "all mine");
        check(made(comparison, ConflictChoice::Theirs) == theirs, "all theirs");
        ByteOffset end{0};
        for (std::int64_t index = 0; index < comparison.count(); ++index) {
            const ComparedChange change = comparison.change(index);
            check(change.mineBytes.start >= end, "changes are in order");
            check(!change.mineBytes.isEmpty() || !change.theirsBytes.isEmpty(), "and each has something");
            end = change.mineBytes.end;
            const std::string both = comparison.textChange(index, ConflictChoice::Both).text;
            check(both.starts_with(comparison.mine().string(change.mineBytes)) &&
                      both.ends_with(comparison.theirs().string(change.theirsBytes)),
                  "both has all of each");
        }
    }
}

} // namespace

void testConflicts() {
    testChoosingChangeByChange();
    testTheEndOfAText();
    testChoicesAreExact();
}

} // namespace transom::checks
