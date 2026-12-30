#include "Checks.h"
#include "OpenedText.h"

#include <cstdint>
#include <random>
#include <source_location>
#include <string>
#include <string_view>
#include <vector>

namespace transom::checks {

namespace {

void compare(const OpenedText& opened) {
    while (opened.document->needsCompareJob()) {
        CompareJob* job = opened.document->startCompareJob();
        job->run();
        opened.document->finishCompareJob(job);
        transomReleaseCompareJob(job);
    }
}

void compare(const OpenedText& opened, const std::string& before) {
    opened.document->compareWith(Rope::fromText(before));
    compare(opened);
}

// Each change: "+" for added, "~" for modified, or "-" for removed, with its lines now and before, counted from 1.
std::string described(const OpenedText& opened) {
    const auto range = [](const LineRange& lines) {
        return std::to_string(lines.first.value + 1) + "-" + std::to_string(lines.end.value);
    };
    std::string all;
    for (std::int64_t index = 0; index < opened.document->lineChangeCount(); ++index) {
        const LineChange change = opened.document->lineChange(index);
        all += all.empty() ? "" : " ";
        switch (change.kind()) {
        case LineChangeKind::Added:
            all += "+" + range(change.lines);
            break;
        case LineChangeKind::Modified:
            all += "~" + range(change.lines) + "<" + range(change.before);
            break;
        case LineChangeKind::Removed:
            all += "-" + std::to_string(change.lines.first.value + 1) + "<" + range(change.before);
            break;
        }
    }
    return all;
}

void expectChanges(const std::string& before, const std::string& text, std::string_view expected,
                   const std::source_location& where = std::source_location::current()) {
    const OpenedText opened(text);
    compare(opened, before);
    check(described(opened) == expected, "expected " + std::string(expected) + ", found " + described(opened), where);
}

// Makes the changes to the text before, which has to give the text there is now.
bool isRight(const OpenedText& opened, const std::string& before) {
    std::string made;
    std::int64_t from = 0;
    const Rope old = Rope::fromText(before);
    const auto oldStart = [&](LineIndex line) {
        return line.value < old.lineCount() ? old.lineStart(line).value : old.byteCount();
    };
    LineIndex last{-1};
    for (std::int64_t index = 0; index < opened.document->lineChangeCount(); ++index) {
        const LineChange change = opened.document->lineChange(index);
        const std::int64_t start = oldStart(change.before.first);
        const bool isApart = change.lines.first > last || index == 0;
        const bool isEmpty = change.lines.first == change.lines.end && change.before.first == change.before.end;
        if (start < from || !isApart || isEmpty) {
            return false;
        }
        made += before.substr(static_cast<std::size_t>(from), static_cast<std::size_t>(start - from));
        made += opened.textIn(opened.document->bytesOf(change));
        from = oldStart(change.before.end);
        last = change.lines.end;
    }
    made += before.substr(static_cast<std::size_t>(from));
    return made == opened.document->string();
}

void testWhatDiffers() {
    expectChanges("one\ntwo\n", "one\ntwo\n", "");
    expectChanges("", "", "");
    expectChanges("", "one\n", "+1-1");
    expectChanges("one\n", "", "-1<1-1");
    expectChanges("one\ntwo\n", "one\nnew\ntwo\n", "+2-2");
    expectChanges("one\ntwo\n", "one\ntwo\nthree", "+3-3");
    expectChanges("one\ntwo\nthree\n", "one\nthree\n", "-2<2-2");
    expectChanges("one\ntwo\n", "one\n", "-2<2-2");
    expectChanges("one\ntwo\nthree\n", "one\nTWO\nthree\n", "~2-2<2-2");
    expectChanges("one\ntwo\nthree\n", "one\n2\n2.5\nthree\n", "~2-3<2-2");
    // A newline at the end, added or taken away, changes the line it ends.
    expectChanges("one\ntwo", "one\ntwo\n", "~2-2<2-2");
    expectChanges("one\r\ntwo\r\n", "one\ntwo\r\n", "~1-1<1-1");
    expectChanges("a\nb\nc\nd\ne\n", "A\nb\nc\nnew\nd\n", "~1-1<1-1 +4-4 -6<5-5");
}

void testAnAddedFunctionStaysWhole() {
    const std::string first = "func a() {\n    one()\n}\n\n";
    const std::string last = "func c() {\n    three()\n}\n";
    expectChanges(first + last, first + "func b() {\n    two()\n}\n\n" + last, "+5-8");
}

void testAMovedBlockIsRemovedAndAdded() {
    expectChanges("a\nb\nc\nd\ne\n", "c\nd\ne\na\nb\n", "-1<1-2 +4-5");
}

void testChangesFollowTyping() {
    const std::string before = "one\ntwo\nthree\nfour\n";
    const OpenedText opened(before);
    compare(opened, before);
    opened.putCursor(opened.place("three"));
    opened.view->insertText("x");
    check(described(opened) == "~3-3<3-3", "a line that's typed in: " + described(opened));
    opened.view->removeBackward();
    check(described(opened).empty(), "the same line again");
    opened.putCursor(opened.place("two"));
    opened.view->insertText("new\n");
    check(described(opened) == "+2-2", "a line that's put in: " + described(opened));
    opened.view->undo();
    opened.view->removeLines();
    check(described(opened) == "-2<2-2", "a line that's gone: " + described(opened));
    opened.view->undo();
    check(described(opened).empty(), "undone");
    check(!opened.document->needsCompareJob(), "none of it needs a job");

    opened.document->addArriving({.start = opened.place("four"), .end = opened.place("four")}, "agent\n");
    opened.document->applyArriving();
    check(described(opened) == "+4-4", "a line from elsewhere: " + described(opened));
    opened.document->showText(Rope::fromText("other\n"));
    check(described(opened).empty() && !opened.document->isComparing(), "another text starts without any");
}

void testANewCommit() {
    const OpenedText opened("one\n2\nthree\n");
    compare(opened, "one\ntwo\nthree\n");
    opened.document->compareWith(Rope::fromText("one\n2\nthree\n"));
    check(described(opened) == "~2-2<2-2", "the changes stay until they've been compared");
    compare(opened);
    check(described(opened).empty(), "a commit of what's there");
}

void testTypingDuringAJob() {
    const std::string before = "one\ntwo\nthree\nfour\n";
    const OpenedText opened("one\n2\nthree\nfour\n");
    opened.document->compareWith(Rope::fromText(before));
    CompareJob* job = opened.document->startCompareJob();
    opened.putCursor(opened.place("four"));
    opened.view->insertText("new\n");
    opened.putCursor({0});
    opened.view->insertText("0\n");
    job->run();
    opened.document->finishCompareJob(job);
    transomReleaseCompareJob(job);
    check(described(opened) == "+1-1 ~3-3<2-2 +5-5", "what was typed meanwhile: " + described(opened));

    // One for a commit there's a newer one than.
    opened.document->compareWith(Rope::fromText(before));
    CompareJob* late = opened.document->startCompareJob();
    opened.document->compareWith(opened.document->currentText());
    late->run();
    opened.document->finishCompareJob(late);
    transomReleaseCompareJob(late);
    check(opened.document->needsCompareJob(), "an old job changes nothing");
}

void testPuttingBack() {
    const std::string before = "one\r\ntwo\r\nthree\r\nfour\r\nsix";
    const std::string text = "one\r\nthree!\r\nnew\r\nfour\r\nfive\r\n";
    const OpenedText opened(text);
    compare(opened, before);
    const LineChange last = opened.document->lineChange(opened.document->lineChangeCount() - 1);
    check(opened.view->putBack(last), "the last change");
    check(!opened.view->putBack(last), "one that's gone");
    check(opened.document->string() == "one\r\nthree!\r\nnew\r\nfour\r\nsix", "only that one is put back");
    opened.view->undo();
    check(opened.document->string() == text, "and it can be undone");
    opened.view->selectAll();
    check(opened.view->putBackAtCursors(), "everything");
    check(opened.document->string() == before, "every byte is as it was");
    check(opened.document->lineChangeCount() == 0 && !opened.view->putBackAtCursors(), "nothing more to put back");
    opened.view->undo();
    check(opened.document->string() == text, "all of it is one step");
}

void testGoingToChanges() {
    const OpenedText opened("1\nb\nc\nd2\nd3\ne\ng\n");
    compare(opened, "a\nb\nc\nd\ne\nf\ng\n");
    check(described(opened) == "~1-1<1-1 ~4-5<4-4 -7<6-6", "three changes: " + described(opened));
    const auto line = [&] { return opened.document->lineOf(opened.view->primarySelection().head).value + 1; };
    opened.view->goToLineChange(false);
    check(line() == 4, "the next one, and not the one it's in");
    opened.view->goToLineChange(false);
    check(line() == 7, "removed lines");
    check(opened.view->goToLineChange(false) == SearchStep::StartedOver && line() == 1, "the first one again");
    check(opened.view->goToLineChange(true) == SearchStep::StartedOver && line() == 7, "back from the first one");
    opened.putCursor(opened.document->startOf({4}));
    opened.view->goToLineChange(true);
    check(line() == 4, "the start of the one it's in");
    opened.view->setSelection(opened.document->startOf({1}), opened.document->startOf({3}));
    check(opened.view->lineChangesAtCursors().empty(), "a selection that ends in front of one");
}

void testRandomEdits() {
    // The same edits on every run, so a failure can be found again.
    std::mt19937 random(8); // NOLINT(bugprone-random-generator-seed)
    const auto randomLines = [&](unsigned most) {
        static constexpr std::string_view kLines[] = {"a\n", "b\n", "}\n", "\n", "日本\n", "  c\r\n", "d", "a\nb\n}\n"};
        std::string text;
        for (unsigned count = random() % (most + 1); count > 0; --count) {
            text += kLines[random() % std::size(kLines)];
        }
        return text;
    };
    for (int story = 0; story < 400; ++story) {
        const std::string before = randomLines(30);
        const OpenedText opened(story % 2 == 0 ? before : randomLines(30));
        compare(opened, before);
        check(isRight(opened, before), "a whole text");
        for (int step = 0; step < 12; ++step) {
            const std::string text = opened.document->string();
            const unsigned kind = random() % 8;
            CompareJob* job = nullptr;
            if (kind == 7) {
                opened.document->compareWith(Rope::fromText(before));
                job = opened.document->startCompareJob();
            }
            if (kind == 0) {
                opened.view->undo();
            } else if (kind == 1 && opened.document->lineChangeCount() > 0) {
                const auto count = static_cast<unsigned>(opened.document->lineChangeCount());
                opened.view->putBack(opened.document->lineChange(random() % count));
                check(opened.document->lineChangeCount() < count, "one fewer after putting it back");
            } else {
                SelectionSpans spans;
                for (unsigned cursors = 1 + (random() % 3); cursors > 0; --cursors) {
                    const ByteRange range = randomRange(random, text, 12);
                    spans.push_back({.anchor = range.start, .head = range.end});
                }
                opened.view->selectSpans(spans);
                opened.view->insertText(randomLines(3));
            }
            if (job != nullptr) {
                job->run();
                opened.document->finishCompareJob(job);
                transomReleaseCompareJob(job);
            }
            check(isRight(opened, before), "the changes after an edit, in story " + std::to_string(story));
        }
        opened.view->selectAll();
        opened.view->putBackAtCursors();
        check(opened.document->string() == before, "everything put back");
        check(opened.document->lineChangeCount() == 0, "nothing is different then");
    }
}

void testALargeEdit() {
    std::string before;
    std::string text;
    for (int line = 0; line < 20'000; ++line) {
        before += "line " + std::to_string(line) + "\n";
        text += (line % 100 == 0 ? "changed " : "line ") + std::to_string(line) + "\n";
    }
    const OpenedText opened(before);
    compare(opened, before);
    opened.view->selectAll();
    opened.view->insertText(text);
    check(opened.document->needsCompareJob(), "too much to compare between two frames");
    check(isRight(opened, before), "it's one change until then");
    compare(opened);
    check(opened.document->lineChangeCount() == 200 && isRight(opened, before), "and then as many as there are");
}

} // namespace

void testLineChanges() {
    testWhatDiffers();
    testAnAddedFunctionStaysWhole();
    testAMovedBlockIsRemovedAndAdded();
    testChangesFollowTyping();
    testANewCommit();
    testTypingDuringAJob();
    testPuttingBack();
    testGoingToChanges();
    testRandomEdits();
    testALargeEdit();
}

} // namespace transom::checks
