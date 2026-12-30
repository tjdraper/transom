#include "Checks.h"

#include "TransomCore/NameQuery.h"

#include <algorithm>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace transom::checks {

namespace {

// The name with what was typed in brackets, or nothing when it doesn't match.
std::string marked(const std::string& typed, const std::string& name) {
    const NameMatch match = NameQuery(typed).match(name);
    if (!match.isMatch()) {
        return "";
    }
    std::string found;
    std::int64_t end = 0;
    for (std::int64_t index = 0; index < match.partCount(); ++index) {
        const ByteRange part = match.part(index);
        found += name.substr(static_cast<std::size_t>(end), static_cast<std::size_t>(part.start.value - end));
        found += "[" +
                 name.substr(static_cast<std::size_t>(part.start.value),
                             static_cast<std::size_t>(part.end.value - part.start.value)) +
                 "]";
        end = part.end.value;
    }
    return found + name.substr(static_cast<std::size_t>(end));
}

std::string best(const std::string& typed, const std::vector<std::string>& names) {
    const NameQuery query(typed);
    return *std::ranges::max_element(names, [&](const std::string& one, const std::string& other) {
        return query.match(one).score() < query.match(other).score();
    });
}

void testWhatMatches() {
    check(marked("sal", "Save All") == "[S]ave [Al]l", "letters in order, with the starts of words first");
    check(marked("save all", "Save All") == "[Save] [All]", "words");
    check(marked("all sav", "Save All") == "[Sav]e [All]", "words in any order");
    check(marked("dlb", "Go to Last Breadcrumb").empty(), "a letter that isn't there");
    check(marked("las", "sal").empty(), "letters out of order");
    check(marked("fo", "Go to Folder") == "Go to [Fo]lder", "a word's start over letters apart");
    check(marked("utf16", "UTF-16 LE") == "[UTF]-[16] LE", "past a hyphen");
    check(marked("tab", "Tab\xE2\x80\xA6") == "[Tab]\xE2\x80\xA6", "with an ellipsis after it");
    check(marked("\xC3\x89t", "\xC3\xA9tat") == "[\xC3\xA9t]at", "letters outside ASCII in either case");
    check(marked("", "Save") == "Save" && marked("  ", "Save") == "Save", "nothing typed matches everything");
    check(marked("a", "").empty() && NameQuery(" ").isEmpty(), "nothing at all");
}

void testWhatIsBetter() {
    check(best("save", {"Select All in Value Editor", "Close and Save", "Save All"}) == "Save All", "at the start");
    check(best("save", {"Save All", "Save"}) == "Save", "the whole name");
    check(best("gl", {"Toggle Line", "Go to Line\xE2\x80\xA6"}) == "Go to Line\xE2\x80\xA6", "the starts of words");
    check(best("fold", {"New Folder", "Find Old Lines"}) == "New Folder", "letters together");
}

} // namespace

void testNameQueries() {
    testWhatMatches();
    testWhatIsBetter();
}

} // namespace transom::checks
