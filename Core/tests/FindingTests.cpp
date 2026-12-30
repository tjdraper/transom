#include "Checks.h"
#include "OpenedText.h"

#include <cstdint>
#include <memory>
#include <random>
#include <source_location>
#include <string>
#include <string_view>
#include <vector>

namespace transom::checks {

namespace {

void expectMatches(const std::string& text, const SearchQuery& query, std::string_view expected,
                   const std::source_location& where = std::source_location::current()) {
    const OpenedText opened(text);
    opened.find(query);
    check(opened.matched() == expected, "expected " + std::string(expected) + ", found " + opened.matched(), where);
}

void testWhatMatches() {
    expectMatches("Order order ORDERS", {.text = "order"}, "|Order|order|ORDER|");
    expectMatches("Order order ORDERS", {.text = "order", .matchesCase = true}, "|order|");
    expectMatches("Order order ORDERS", {.text = "order", .isWholeWords = true}, "|Order|order|");
    expectMatches("ÉTÉ été étés", {.text = "été", .isWholeWords = true}, "|ÉTÉ|été|");
    expectMatches("aaaaa", {.text = "aa"}, "|aa|aa|");
    expectMatches("a.c abc", {.text = "a.c"}, "|a.c|");
    expectMatches("a.c abc", {.text = "a.c", .isRegex = true}, "|a.c|abc|");
    expectMatches("one\ntwo\n", {.text = "", .isRegex = true}, "|");
    expectMatches("one\ntwo\n", {.text = "x*", .isRegex = true}, "|");
    expectMatches("foobar foo", {.text = "foo|foobar", .isWholeWords = true, .isRegex = true}, "|foobar|foo|");
    expectMatches("日本 日", {.text = "日.", .isRegex = true}, "|日本|");
}

void testLineEndingsMatchAlike() {
    for (const std::string_view ending : {"\n", "\r\n"}) {
        std::string text = "one two";
        text += ending;
        text += "two";
        text += ending;
        const std::string across = "|two" + std::string(ending) + "two|";
        expectMatches(text, {.text = "two$", .isRegex = true}, "|two|two|");
        expectMatches(text, {.text = "^two", .isRegex = true}, "|two|");
        expectMatches(text, {.text = "t.*", .isRegex = true}, "|two|two|");
        expectMatches(text, {.text = "two\\ntwo", .isRegex = true}, across);
        expectMatches(text, {.text = "two\ntwo"}, across);
    }
    expectMatches("one\r\ntwo\n", {.text = "\\r", .isRegex = true}, "|\r|");
}

void testAPatternThatIsntOne() {
    const OpenedText opened("(one");
    opened.find({.text = "(one", .isRegex = true});
    check(!opened.view->searchProblem().empty() && opened.view->matchCount() == 0, "a group that never ends");
    opened.find({.text = "(one"});
    check(opened.view->searchProblem().empty() && opened.view->matchCount() == 1, "the same as plain text");
}

void testGoingToMatches() {
    const OpenedText opened("one two one two one");
    const DocumentView& view = *opened.view;
    opened.find({.text = "one"});
    opened.putCursor({1});
    check(opened.view->goToMatch(false) == SearchStep::Found, "the next");
    check(view.primarySelection().anchor == ByteOffset{8} && view.selectedMatch() == 1, "it's selected");
    opened.view->goToMatch(false);
    check(opened.view->goToMatch(false) == SearchStep::StartedOver && view.selectedMatch() == 0, "past the last");
    check(opened.view->goToMatch(true) == SearchStep::StartedOver && view.selectedMatch() == 2, "before the first");
    check(opened.view->goToMatch(true) == SearchStep::Found && view.selectedMatch() == 1, "the one before");
    opened.view->selectMatches();
    check(view.selectionCount() == 3, "all of them");
    opened.find({.text = "three"});
    check(opened.view->goToMatch(false) == SearchStep::NoneFound, "nothing to go to");
}

void testSearchingInASelection() {
    const OpenedText opened("one one one one");
    opened.view->selectSpans({{.anchor = {2}, .head = {7}}, {.anchor = {8}, .head = {12}}});
    opened.view->searchInSelections(true);
    opened.find({.text = "one"});
    check(opened.matches() == std::vector<ByteRange>{{.start = {4}, .end = {7}}, {.start = {8}, .end = {11}}},
          "only what's wholly inside");
    opened.view->replaceMatches("three");
    check(opened.document->string() == "one three three one", "only those are replaced");
    opened.find({.text = "e"});
    check(opened.view->matchCount() == 5, "what was searched in grew with its text");
    opened.view->searchInSelections(false);
    opened.find();
    check(opened.view->matchCount() == 6, "and everywhere again");

    opened.view->selectAll();
    opened.view->searchInSelections(true);
    opened.document->setText("e");
    opened.find();
    check(opened.view->matchCount() == 1 && !opened.view->searchesInSelections(), "a new text has no such place");
}

std::string replaced(const std::string& text, const SearchQuery& query, const std::string& with) {
    const OpenedText opened(text);
    opened.find(query);
    opened.view->replaceMatches(with);
    std::string result = opened.document->string();
    opened.view->undo();
    check(opened.document->string() == text && !opened.document->canUndo(), "one step takes it all back");
    opened.view->redo();
    check(opened.document->string() == result, "and does it again");
    return result;
}

void testReplacing() {
    const auto regex = [](const std::string& text) { return SearchQuery{.text = text, .isRegex = true}; };
    check(replaced("a.b a.b", {.text = "a.b"}, "$1\\n") == "$1\\n $1\\n", "plain text means itself");
    check(replaced("one=1, two=2", regex("(\\w+)=(\\d)"), "$2=$1") == "1=one, 2=two", "groups by number");
    check(replaced("one=1", regex("(?<name>\\w+)=(?P<value>\\d)"), "${value}:${name}") == "1:one", "groups by name");
    check(replaced("foo(1)", regex(R"(foo\((\d)\))"), "$this->foo($1, $9, ${no})") == "$this->foo(1, $9, ${no})",
          "a dollar sign that names no group");
    check(replaced("ab", regex("(a)(b)"), "$10$0") == "a0ab", "the longest number that's a group");
    check(replaced("Models", regex(R"(M\w+)"), R"(App\\Models\Q\$1)") == R"(App\Models\Q$1)", "backslashes");
    check(replaced("one two", regex(R"((\w+) (\w+))"), R"(\u$1 \U$2\E x\ty)") == "One TWO x\ty", "cases and tabs");
    SearchQuery words = regex("(?<first>o)ne|(o)ther");
    words.isWholeWords = true;
    check(replaced("one other ones", words, "[$1$2]") == "[o] [o] ones", "groups in whole words");
    check(replaced("a\r\nb\r\n", regex("a(\\n)b"), "b$1\\na") == "b\r\n\r\na\r\n", "line endings stay the file's");
    check(replaced("\\bone one", regex("^\\\\bone"), "x") == "x one", "what's around a match counts");
    check(replaced("one one", regex("\\bone$"), "x") == "one x", "so does the end of its line");
}

void testReplacingOneAtATime() {
    const OpenedText opened("one one one");
    opened.find({.text = "one"});
    check(opened.view->replaceMatch("oneone") == SearchStep::Found && opened.view->selectedMatch() == 0,
          "it first goes to one");
    opened.view->replaceMatch("oneone");
    check(opened.document->string() == "oneone one one", "the one that's selected");
    check(opened.view->primarySelection().anchor == ByteOffset{7}, "and past what took its place");
    opened.view->undo();
    check(opened.document->string() == "one one one", "undone");
}

void testManyAreReplacedAtOnce() {
    std::string text;
    std::string expected;
    for (int line = 0; line < 20000; ++line) {
        text += "$name = $name;\r\n";
        expected += "$other = $other;\r\n";
    }
    check(replaced(text, {.text = "$name"}, "$other") == expected, "40,000 of them, byte for byte");
}

void testMatchesFollowTheText() {
    // The same edits on every run, so a failure can be found again.
    std::mt19937 random(7); // NOLINT(bugprone-random-generator-seed)
    const std::vector<std::string> pieces{"a", "aa", "ab", "b", "\n", "\r\n", " ", "日", "\ta"};
    std::string text;
    for (int piece = 0; piece < 400; ++piece) {
        text += pieces[random() % pieces.size()];
    }
    for (const SearchQuery& query :
         {SearchQuery{.text = "a"}, SearchQuery{.text = "ab"}, SearchQuery{.text = "a", .isWholeWords = true},
          SearchQuery{.text = "a\\s+a", .isRegex = true}}) {
        const OpenedText opened(text);
        opened.find(query);
        for (int step = 0; step < 300; ++step) {
            const std::string now = opened.document->string();
            opened.view->selectSpans({});
            const ByteRange range = randomRange(random, now, 8);
            opened.view->setSelection(range.start, range.end);
            if (step % 3 == 0) {
                const ByteRange other = randomRange(random, now, 4);
                opened.view->addCursor(other.start);
            }
            if (step % 7 == 0) {
                opened.view->undo();
            } else {
                opened.view->insertText(pieces[random() % pieces.size()]);
            }
            opened.find();
            const OpenedText again(opened.document->string());
            again.find(query);
            check(opened.matches() == again.matches(), "the same as looking through all of it again");
        }
    }
}

void testTypingDuringASearch() {
    const OpenedText opened("one two one");
    opened.view->search({.text = "one"});
    const std::unique_ptr<SearchJob, OpenedText::Release> job(opened.view->startSearchJob());
    check(!opened.view->needsSearchJob(), "one at a time");
    opened.putCursor({0});
    opened.view->insertText("one ");
    job->run();
    opened.view->finishSearchJob(job.get());
    check(opened.view->needsSearchJob(), "the text it read is gone");
    opened.find();
    check(opened.view->matchCount() == 3, "so it's looked through again");

    opened.view->search({.text = "two"});
    opened.view->finishSearchJob(job.get());
    check(opened.view->matchCount() == 0, "a job for another search says nothing");

    const std::unique_ptr<SearchJob, OpenedText::Release> stopped(opened.view->startSearchJob());
    stopped->stop();
    stopped->run();
    opened.view->finishSearchJob(stopped.get());
    check(opened.view->needsSearchJob(), "nor does one that was stopped");
}

} // namespace

void testFinding() {
    testWhatMatches();
    testLineEndingsMatchAlike();
    testAPatternThatIsntOne();
    testGoingToMatches();
    testSearchingInASelection();
    testReplacing();
    testReplacingOneAtATime();
    testManyAreReplacedAtOnce();
    testMatchesFollowTheText();
    testTypingDuringASearch();
}

} // namespace transom::checks
