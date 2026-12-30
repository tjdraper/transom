#include "TransomCore/ConflictComparison.h"

#include "Comparing/LineComparison.h"

#include <algorithm>
#include <iterator>
#include <utility>

namespace transom {

namespace {

LineRange linesOf(const Rope& text, ByteRange range) {
    const LineIndex first = text.line(range.start);
    const LineIndex last = text.line(range.end);
    const bool isWhole = range.isEmpty() || text.lineStart(last) == range.end;
    return {.first = first, .end = isWhole ? last : last + 1};
}

} // namespace

void ConflictComparison::add(ByteRange conflict, const std::string& other) {
    const std::int64_t moved = changes_.empty() ? 0 : theirs_.byteCount() - mine_.byteCount();
    const Rope text = Rope::fromText(other);
    const ByteRange placed{.start = conflict.start + moved, .end = conflict.end + moved};
    theirs_ = theirs_.replacing(placed, text);
    std::vector<ComparedChange> found =
        compare(conflict, {.start = placed.start, .end = placed.start + text.byteCount()});
    std::ranges::move(found, std::back_inserter(changes_));
}

std::vector<ComparedChange> ConflictComparison::compare(ByteRange mine, ByteRange theirs) const {
    const Rope other = theirs_.slice(theirs);
    if (mine.length() == theirs.length() && Rope::sameStart(mine_.slice(mine), other) == theirs.length()) {
        return {};
    }
    const LineRange mineLines = linesOf(mine_, mine);
    const LineRange theirsLines = linesOf(theirs_, theirs);
    std::vector<ComparedChange> changes;
    for (const LineChange& change : compareLines(mine_, mineLines, theirs_, theirsLines)) {
        const ChangedBytes bytes = changedBytes(mine_, theirs_, change);
        changes.push_back(
            {.mine = change.before, .theirs = change.lines, .mineBytes = bytes.before, .theirsBytes = bytes.now});
    }
    if (isExact(changes, mine, other)) {
        return changes;
    }
    // Comparing by line doesn't count a newline that only one of them ends with.
    return {{.mine = mineLines, .theirs = theirsLines, .mineBytes = mine, .theirsBytes = theirs}};
}

// Whether taking all of the other side's lines makes its very text.
bool ConflictComparison::isExact(const std::vector<ComparedChange>& changes, ByteRange mine, const Rope& other) const {
    Rope made;
    const auto add = [&](const Rope& part) {
        made = made.replacing({.start = made.endOffset(), .end = made.endOffset()}, part);
    };
    ByteOffset end = mine.start;
    for (const ComparedChange& change : changes) {
        if (change.mineBytes.start < end || change.mineBytes.end > mine.end) {
            return false;
        }
        add(mine_.slice({.start = end, .end = change.mineBytes.start}));
        add(theirs_.slice(change.theirsBytes));
        end = change.mineBytes.end;
    }
    add(mine_.slice({.start = end, .end = mine.end}));
    return made.byteCount() == other.byteCount() && Rope::sameStart(made, other) == other.byteCount();
}

TextChange ConflictComparison::textChange(std::int64_t index, ConflictChoice choice) const {
    const ComparedChange compared = change(index);
    TextChange made{.range = compared.mineBytes, .text = {}};
    if (choice != ConflictChoice::Theirs) {
        made.text = mine_.string(compared.mineBytes);
    }
    if (choice == ConflictChoice::Theirs || choice == ConflictChoice::Both) {
        const std::string theirs = theirs_.string(compared.theirsBytes);
        const bool isJoined = choice == ConflictChoice::Both && compared.canKeepBoth() && !made.text.ends_with('\n') &&
                              !theirs.starts_with('\n') && !theirs.starts_with("\r\n");
        if (isJoined) {
            made.text += theirs.find("\r\n") == std::string::npos ? "\n" : "\r\n";
        }
        made.text += theirs;
    }
    return made;
}

} // namespace transom
