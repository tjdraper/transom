#include "Checks.h"
#include "OpenedText.h"
#include "TransomCore/ArrivingText.h"
#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"
#include "TransomCore/LineTable.h"
#include "TransomCore/RowLayout.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <random>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace transom::checks {

namespace {

struct Release {
    void operator()(Document* document) const { transomReleaseDocument(document); }
    void operator()(DocumentView* view) const { transomReleaseDocumentView(view); }
};
using OwnedDocument = std::unique_ptr<Document, Release>;
using OwnedView = std::unique_ptr<DocumentView, Release>;

struct Opened {
    OwnedDocument document;
    OwnedView view;
};

Opened documentWith(std::string text) {
    OwnedDocument document(Document::create());
    OwnedView view(DocumentView::create(document.get()));
    document->setText(std::move(text));
    document->readFormat();
    return {.document = std::move(document), .view = std::move(view)};
}

void replaceIn(std::string& text, ByteRange range, std::string_view inserted) {
    text.replace(static_cast<std::size_t>(range.start.value), static_cast<std::size_t>(range.length()), inserted);
}

// Makes the document's pending changes to `text`, as the protocol's client does.
void takePendingChanges(Document& document, std::string& text) {
    for (std::int32_t index = 0; index < document.pendingChangeCount(); ++index) {
        const TextChange change = document.pendingChange(index);
        replaceIn(text, change.range, change.text);
    }
    document.clearPendingChanges();
}

void checkFragments(const DocumentView& view) {
    std::int64_t previousRow = -1;
    for (std::int32_t index = 0; index < view.fragmentCount(); ++index) {
        const Fragment fragment = view.fragment(index);
        check(fragment.row >= previousRow, "rows are in order");
        previousRow = fragment.row;
        check(view.offsetInFragment(index, fragment.textLength) == fragment.end, "a fragment's end");
        check(view.utf16InFragment(index, fragment.start) == 0, "a fragment's start");
        check(view.utf16InFragment(index, fragment.end) == fragment.textLength, "a fragment's end, the other way");
    }
}

void testEditsUndoAndPendingChanges() {
    for (unsigned seed = 0; seed < 60; ++seed) {
        std::mt19937 random(seed);
        std::string expected = randomText(random, 200);
        const Opened document = documentWith(expected);
        document.view->setLayoutMetrics({.wrapWidth = seed % 2 == 0 ? 0.0 : 160.0});
        std::string shared = expected;
        std::vector<std::string> versions{expected};
        for (int step = 0; step < 40; ++step) {
            const ByteRange range = randomRange(random, expected, 20);
            std::string inserted = randomText(random, 4);
            if (range.isEmpty() && inserted.empty()) {
                inserted = "z";
            }
            document.view->replace(range, inserted);
            replaceIn(expected, range, inserted);
            check(document.document->string() == expected, "text after an edit");
            takePendingChanges(*document.document, shared);
            check(shared == expected, "pending changes make the same text");
            versions.push_back(expected);
            check(document.view->layoutViewport(static_cast<double>(random() % 20), 30, 0, 500) >= 0, "the top row");
            checkFragments(*document.view);
        }
        for (std::size_t version = versions.size() - 1; version-- > 0;) {
            document.view->undo();
            check(document.document->string() == versions[version], "text after undo");
        }
        check(!document.document->canUndo(), "nothing left to undo");
        for (std::size_t version = 1; version < versions.size(); ++version) {
            document.view->redo();
            check(document.document->string() == versions[version], "text after redo");
        }
        takePendingChanges(*document.document, shared);
        check(shared == expected, "undo and redo are pending changes too");
    }
}

void testChangesFromElsewhere() {
    for (unsigned seed = 0; seed < 60; ++seed) {
        std::mt19937 random(seed);
        std::string text = randomText(random, 200);
        const Opened document = documentWith(text);
        for (int step = 0; step < 20; ++step) {
            const std::string before = text;
            const ByteRange first = randomRange(random, text, 10);
            const std::string rest = text.substr(static_cast<std::size_t>(first.end.value));
            ByteRange second = randomRange(random, rest, 10);
            second = {.start = second.start + first.end.value, .end = second.end + first.end.value};
            const std::string one = randomText(random, 3) + "x";
            const std::string two = randomText(random, 3);
            document.view->setSelection(second.start, second.end);

            document.document->addArriving(first, one);
            document.document->addArriving(second, two);
            document.document->applyArriving();

            replaceIn(text, second, two);
            replaceIn(text, first, one);
            check(document.document->string() == text, "text after changes from elsewhere");
            check(document.document->pendingChangeCount() == 0, "they aren't sent back");
            document.view->undo();
            check(document.document->string() == before, "they're undone as one step");
            document.view->redo();
            check(document.document->string() == text, "and redone");
            document.document->clearPendingChanges();
        }
    }
}

void testACursorStaysWithItsText() {
    const Opened document = documentWith("one\ntwo\nthree\n");
    document.view->setSelection({4}, {7});
    document.document->addArriving({.start = {0}, .end = {3}}, "first");
    document.document->addArriving({.start = {8}, .end = {13}}, "3");
    document.document->applyArriving();
    const SelectionSpan moved = document.view->primarySelection();
    check(document.document->string() == "first\ntwo\n3\n", "both changes were made");
    check(moved.anchor == ByteOffset{6} && moved.head == ByteOffset{9}, "the same word is still selected");

    document.view->setSelection({1}, {1});
    document.document->replaceFromElsewhere(Rope::fromText("first\nzwei\n3\n"));
    check(document.document->string() == "first\nzwei\n3\n", "a whole new text");
    check(document.view->primarySelection().head == ByteOffset{1}, "the cursor before the change stays");
    document.view->undo();
    check(document.document->string() == "first\ntwo\n3\n", "undone in one step");
}

void testAReloadKeepsItsPlace() {
    std::string text;
    for (int function = 0; function < 40; ++function) {
        text += "function f" + std::to_string(function) + "() {\n    one();\n    two();\n}\n";
    }
    const OpenedText opened(text, "javascript");
    opened.view->toggleFold({40}, false);
    opened.view->scrollTo({80}, 0.25);
    opened.putCursor(opened.document->startOf({101}) + 6);
    const std::string onTop =
        opened.textIn({.start = opened.document->startOf({80}), .end = opened.document->endOf({80})});

    opened.document->addArriving({.start = {0}, .end = {0}}, "// Two lines\n// at the top\n");
    const ByteOffset sameLine = opened.document->startOf({101}) + 9;
    opened.document->addArriving({.start = sameLine, .end = sameLine}, "1");
    opened.document->addArriving({.start = opened.document->startOf({140}), .end = opened.document->startOf({144})},
                                 "");
    opened.document->applyArriving();
    opened.layOut();

    const LineIndex top = opened.view->topLine();
    check(opened.textIn({.start = opened.document->startOf(top), .end = opened.document->endOf(top)}) == onTop &&
              opened.view->rowInTopLine() == 0.25,
          "the same text is at the top");
    check(opened.view->isFolded({42}), "what was folded still is");
    check(opened.view->primarySelection().head == opened.document->startOf({103}) + 6,
          "the cursor stays in a line that changed after it");
    opened.view->undo();
    check(opened.document->string() == text, "one step takes all of it back");
    check(!opened.document->canUndo(), "and there's no other");
}

void testAReloadCanChangeLineEndings() {
    const Opened document = documentWith("one\r\ntwo\r\n");
    document.document->readFormat();
    document.document->addArriving({.start = {3}, .end = {4}}, "");
    document.document->addArriving({.start = {8}, .end = {9}}, "");
    document.document->applyArriving();
    check(document.document->string() == "one\ntwo\n", "every ending changed");
    check(document.document->lineEnding() == LineEnding::Lf, "and what's typed next has the new one");
    document.document->replaceFromElsewhere(Rope::fromText("one\r\ntwo\r\n"));
    check(document.document->lineEnding() == LineEnding::CrLf, "and the old one again");
    document.document->addArriving({.start = {5}, .end = {5}}, "new\n");
    document.document->applyArriving();
    check(document.document->lineEnding() == LineEnding::CrLf, "one line that differs changes nothing");
}

void testANewTextOfWholeCharacters() {
    for (unsigned seed = 0; seed < 300; ++seed) {
        std::mt19937 random(seed);
        const Opened document = documentWith(randomText(random, 6));
        const std::string next = randomText(random, 6);
        document.document->replaceFromElsewhere(Rope::fromText(next));
        check(document.document->string() == next, "a whole new text, byte for byte");
        const ByteOffset head = document.view->primarySelection().head;
        check(characterStart(next, static_cast<std::size_t>(head.value)) == static_cast<std::size_t>(head.value),
              "the cursor is between characters");
    }
}

void testATextThatArrivesInPieces() {
    const Opened document = documentWith("");
    ArrivingText arriving(14, 4, Rope::fromText("one\ntw"));
    document.document->showText(arriving.text());
    check(document.document->lines() == 4, "every line has its place from the start");
    const TextPiece asked = arriving.next();
    check(arriving.take(asked, {6}, {1}, 14, Rope::fromText("o\nthree\n")), "the rest");
    document.document->takeArrived(arriving.text(), {.start = {6}, .end = {14}});
    check(document.document->string() == "one\ntwo\nthree\n", "the pieces together");
    check(document.document->lines() == 4, "their lines");
    check(!document.document->canUndo() && document.document->pendingChangeCount() == 0, "arriving isn't an edit");
}

void testLineEndings() {
    const Opened windows = documentWith("one\r\ntwo\r\n");
    check(windows.document->lineEnding() == LineEnding::CrLf, "Windows line endings are noticed");
    windows.view->setSelection({3}, {3});
    windows.view->insertNewline();
    windows.view->paste("a\nb\r\nc\rd", false);
    check(windows.document->string() == "one\r\na\r\nb\r\nc\r\nd\r\ntwo\r\n", "what's typed and pasted uses them");

    const Opened mixed = documentWith("one\r\ntwo\nthree\r\nfour\n");
    std::string shared = mixed.document->string();
    mixed.view->setSelection({5}, {7});
    mixed.document->convertLineEndings(LineEnding::CrLf);
    check(mixed.document->string() == "one\r\ntwo\r\nthree\r\nfour\r\n", "converted to Windows endings");
    mixed.document->convertLineEndings(LineEnding::Lf);
    check(mixed.document->string() == "one\ntwo\nthree\nfour\n", "and to Unix endings");
    check(mixed.view->selectedText() == "tw", "the selection stays on its text");
    takePendingChanges(*mixed.document, shared);
    check(shared == mixed.document->string(), "converting is a pending change");
    mixed.view->undo();
    mixed.view->undo();
    check(mixed.document->string() == "one\r\ntwo\nthree\r\nfour\n", "undo brings back the mixed ones");
    check(documentWith("").document->lineEnding() == LineEnding::Lf, "an empty file has Unix endings");
}

void testIndentation() {
    const Opened tabs = documentWith("a {\n\tb\n\t\tc\n}\n");
    check(tabs.document->indentation().usesTabs, "tabs are noticed");
    const Opened two = documentWith("a:\n  b:\n    c\n  d\n");
    check(!two.document->indentation().usesTabs && two.document->indentation().columns == 2, "two spaces are noticed");
    two.view->setSelection({1}, {1});
    two.view->insertIndent();
    check(two.document->string().starts_with("a :\n"), "Tab reaches the next stop");
    const Opened plain = documentWith("a\nb\n");
    check(!plain.document->indentation().usesTabs && plain.document->indentation().columns == 4,
          "four spaces without a clue");
}

void testFragmentsThatEndInALongCharacter() {
    const Opened document = documentWith("caf\u00E9\n\u00E9 x\n日\none👩\n");
    document.view->layoutViewport(0, 10, 0, 500);
    checkFragments(*document.view);
}

void testCursorsAndMarkedText() {
    const Opened document = documentWith("one\ntwo\nthree\n");
    document.view->setSelection({3}, {3});
    document.view->addCursorOnNextRow(false);
    document.view->addCursorOnNextRow(false);
    document.view->insertText(";");
    document.view->insertText("!");
    check(document.document->string() == "one;!\ntwo;!\nthr;!ee\n", "typing at every cursor");
    document.view->undo();
    check(document.document->string() == "one\ntwo\nthree\n", "typing is undone as one step");
    check(document.view->selectionCount() == 3, "undo brings the cursors back");

    std::string shared = document.document->string();
    document.document->clearPendingChanges();
    document.view->setSelection({3}, {3});
    document.view->setMarkedText("に", 1, 1);
    document.view->setMarkedText("日本", 2, 2);
    check(document.document->string() == "one日本\ntwo\nthree\n", "text being composed");
    document.view->cancelMarkedText();
    check(document.document->string() == "one\ntwo\nthree\n", "composing canceled");
    document.view->setMarkedText("にほんご", 4, 4);
    document.view->insertText("日本語");
    check(document.document->string() == "one日本語\ntwo\nthree\n", "composed text replaced by the final text");
    takePendingChanges(*document.document, shared);
    check(shared == document.document->string(), "composing leaves the right pending changes");
    document.view->undo();
    check(document.document->string() == "one\ntwo\nthree\n", "the composed text is one undo step");

    const Opened clusters = documentWith("a👩‍👩‍👧b🇯🇵🇫🇷e\u0301\r\n");
    clusters.view->move(Motion::DocumentEnd, false);
    for (int index = 0; index < 7; ++index) {
        clusters.view->removeInDirection(Motion::Left);
    }
    check(clusters.document->string().empty(), "deleting takes whole characters");
}

// Three views of one text, edited in any of them, and by other programs.
void testViewsShareTheirText() {
    for (unsigned seed = 0; seed < 60; ++seed) {
        std::mt19937 random(seed);
        std::string expected = randomText(random, 200);
        const Opened first = documentWith(expected);
        Document& document = *first.document;
        const OwnedView second(DocumentView::create(&document));
        OwnedView third(DocumentView::create(&document));
        const std::array<DocumentView*, 2> kept{first.view.get(), second.get()};
        second->setLayoutMetrics({.wrapWidth = 160});
        std::string shared = expected;
        std::vector<std::string> versions{expected};
        for (int step = 0; step < 40; ++step) {
            if (step == 20) {
                third.reset();
                third.reset(DocumentView::create(&document));
            }
            DocumentView& editor = step % 3 == 2 ? *third : *kept.at(static_cast<std::size_t>(step % 3));
            const ByteRange range = randomRange(random, expected, 20);
            const std::string inserted = randomText(random, 4) + "z";
            if (step % 7 == 6) {
                document.addArriving(range, inserted);
                document.applyArriving();
                replaceIn(shared, range, inserted);
            } else {
                editor.replace(range, inserted);
                takePendingChanges(document, shared);
            }
            replaceIn(expected, range, inserted);
            versions.push_back(expected);
            check(document.string() == expected && shared == expected, "the text after an edit in any view");
            for (DocumentView* view : {kept[0], kept[1], third.get()}) {
                const OwnedView fresh(DocumentView::create(&document));
                fresh->setLayoutMetrics({.wrapWidth = view == second.get() ? 160.0 : 0.0});
                view->layoutViewport(0, 1000, 0, 500);
                fresh->layoutViewport(0, 1000, 0, 500);
                check(view->rowCount() == fresh->rowCount(), "every view has the same rows as a new one");
                check(view->fragmentCount() == fresh->fragmentCount(), "and the same fragments");
                checkFragments(*view);
                const auto head = static_cast<std::size_t>(view->primarySelection().head.value);
                check(head <= expected.size() && characterStart(expected, head) == head,
                      "a cursor stays between characters");
            }
        }
        for (std::size_t version = versions.size() - 1; version-- > 0;) {
            kept.at(version % 2)->undo();
            check(document.string() == versions[version], "undone in any view");
        }
        for (std::size_t version = 1; version < versions.size(); ++version) {
            kept.at(version % 2)->redo();
            check(document.string() == versions[version], "redone in any view");
        }
        takePendingChanges(document, shared);
        check(shared == expected, "and sent on once");
    }
}

void testACursorStaysPutWhileAnotherViewIsTypedIn() {
    const Opened typed = documentWith("one\ntwo\nthree\nfour\n");
    const OwnedView other(DocumentView::create(typed.document.get()));
    other->setSelection({8}, {13});
    other->scrollTo({2}, 0.5);

    typed.view->setSelection({3}, {3});
    typed.view->insertText("!");
    typed.view->insertNewline();
    check(other->selectedText() == "three", "the same text is still selected in the other");
    check(other->topLine() == LineIndex{3} && other->rowInTopLine() == 0.5, "and still at its top");
    check(typed.view->primarySelection().head == ByteOffset{5}, "the one typed in follows the typing");

    other->undo();
    check(typed.document->string() == "one!\ntwo\nthree\nfour\n", "undo in the other takes the last step back");
    check(other->primarySelection().head == ByteOffset{4}, "and goes to where it was made");

    typed.view->setSelection({0}, {4});
    other->setSelection({4}, {4});
    other->insertText("?");
    check(typed.view->selectedText() == "one!", "what's typed right after a selection isn't part of it");

    typed.view->setSelection({7}, {7});
    typed.document->convertLineEndings(LineEnding::CrLf);
    check(typed.view->primarySelection().head == ByteOffset{8}, "each view's cursor stays on its line");
    check(other->primarySelection().head == ByteOffset{5}, "whichever the endings are");
    other->undo();
    check(typed.view->primarySelection().head == ByteOffset{7}, "also when that's undone");
}

void testComposingInOneOfSeveralViews() {
    const Opened first = documentWith("one\ntwo\n");
    Document& document = *first.document;
    OwnedView second(DocumentView::create(&document));
    std::string shared = document.string();
    second->setSelection({4}, {4});
    first.view->setSelection({3}, {3});
    first.view->setMarkedText("に", 1, 1);
    check(document.isComposing() && !second->hasMarkedText(), "composing belongs to one view");
    check(second->primarySelection().head == ByteOffset{7}, "and moves the others' cursors");

    second->insertText("x");
    check(document.string() == "oneに\nxtwo\n" && !document.isComposing(), "typing in another commits it");
    second->setMarkedText("日本", 2, 2);
    second.reset();
    check(document.string() == "oneに\nx日本two\n" && !document.isComposing(), "so does closing the view");
    takePendingChanges(document, shared);
    check(shared == document.string(), "with the right pending changes");
    first.view->undo();
    first.view->undo();
    first.view->undo();
    check(document.string() == "one\ntwo\n" && !document.canUndo(), "and each can be undone");
}

void testLineTableMatchesAList() {
    // The same edits on every run, so a failure can be found again.
    std::mt19937 random(2); // NOLINT(bugprone-random-generator-seed)
    std::vector<LineInfo> expected(5000);
    LineTable table;
    table.reset(expected);
    for (int step = 0; step < 1000; ++step) {
        const auto first = static_cast<std::int64_t>(random() % expected.size());
        const std::int64_t count =
            std::min<std::int64_t>(static_cast<std::int64_t>(random() % (step % 30 == 0 ? 2000 : 4)),
                                   static_cast<std::int64_t>(expected.size()) - first);
        std::vector<LineInfo> replacement((random() % (step % 30 == 1 ? 2000 : 4)) + 1);
        for (LineInfo& info : replacement) {
            info = {.length = static_cast<std::int64_t>(random() % 200),
                    .rows = static_cast<std::int64_t>(random() % 5) + 1};
        }
        table.replace({first}, count, replacement);
        expected.erase(expected.begin() + first, expected.begin() + first + count);
        expected.insert(expected.begin() + first, replacement.begin(), replacement.end());

        std::int64_t rows = 0;
        const auto probe = static_cast<std::int64_t>(random() % expected.size());
        for (std::size_t line = 0; line < expected.size(); ++line) {
            if (std::cmp_equal(line, probe)) {
                check(table.firstRow({probe}) == rows, "a line's first row");
                check(table.at({probe}).length == expected[line].length, "a line's length");
                check(table.locate(rows).line.value == probe, "the line at its first row");
                check(table.locate(rows + expected[line].rows - 1).line.value == probe, "the line at its last row");
            }
            rows += expected[line].rows;
        }
        check(table.rowCount() == rows, "how many rows");
        check(table.lineCount() == static_cast<std::int64_t>(expected.size()), "how many lines");
    }
}

void testALongLineIsLaidOutInPlace() {
    // The same edits on every run, so a failure can be found again.
    std::mt19937 random(3); // NOLINT(bugprone-random-generator-seed)
    static constexpr std::array<const char*, 3> kInsertions = {"", "x", "日本 語"};
    {
        const LayoutMetrics metrics{.wrapWidth = 400};
        std::string text;
        while (text.size() < 30000) {
            std::string piece = randomText(random, 5);
            std::erase_if(piece, [](char character) { return character == '\n' || character == '\r'; });
            text += piece;
        }
        Rope rope = Rope::fromText(text);
        std::vector<PieceStart> pieces = layoutLine(rope, {.start = {0}, .end = rope.endOffset()}, metrics);
        for (int step = 0; step < 200; ++step) {
            const ByteRange range = randomRange(random, text, 6);
            const std::string inserted = kInsertions.at(static_cast<std::size_t>(step) % kInsertions.size());
            replaceIn(text, range, inserted);
            rope = rope.replacing(range, Rope::fromText(inserted));
            const ByteRange line{.start = {0}, .end = rope.endOffset()};
            updateLineLayout(pieces, rope, line,
                             {.start = range.start.value,
                              .removed = range.length(),
                              .inserted = static_cast<std::int64_t>(inserted.size())},
                             metrics);
            check(pieces == layoutLine(rope, line, metrics), "wrapped rows after an edit");
        }
    }
}

void testWrappedScrollingKeepsItsPlace() {
    // The same text on every run, so a failure can be found again.
    std::mt19937 random(5); // NOLINT(bugprone-random-generator-seed)
    std::string text;
    for (int line = 0; line < 3000; ++line) {
        for (unsigned word = 0; word < random() % 60; ++word) {
            text += std::string((random() % 12) + 1, 'x') + " ";
        }
        text += '\n';
    }
    const Opened document = documentWith(text);
    document.view->setLayoutMetrics({.wrapWidth = 320});
    double top = document.view->layoutViewport(static_cast<double>(document.view->rowCount()) / 2, 40, 0, 320);
    for (int step = 0; step < 2000 && top >= 1; ++step) {
        const Fragment before = document.view->fragment(0);
        const double previousTop = top;
        top = document.view->layoutViewport(top - 1, 40, 0, 320);
        bool isFound = false;
        for (std::int32_t index = 0; index < document.view->fragmentCount() && !isFound; ++index) {
            const Fragment fragment = document.view->fragment(index);
            if (fragment.start == before.start) {
                isFound = true;
                const double movedBy =
                    (static_cast<double>(fragment.row) - top) - (static_cast<double>(before.row) - previousTop);
                check(std::abs(movedBy - 1) < 0.001, "the text moves by one row");
            }
        }
        check(isFound, "the top row stays on screen");
    }
}

void testAScrollPositionComesBack() {
    std::string text;
    for (int line = 0; line < 500; ++line) {
        text += "line\n";
    }
    const Opened document = documentWith(text);
    document.view->scrollTo({120}, 0.5);
    check(document.view->anchoredTopRow() == 120.5, "scrolled to a line");
    document.view->layoutViewport(document.view->anchoredTopRow(), 30, 0, 500);
    check(document.view->topLine() == LineIndex{120} && document.view->rowInTopLine() == 0.5, "and it says so");
    document.view->scrollTo({9000}, 0);
    check(document.view->topLine() == LineIndex{500}, "a line past the end is the last one");
}

} // namespace

void testDocuments() {
    testEditsUndoAndPendingChanges();
    testChangesFromElsewhere();
    testACursorStaysWithItsText();
    testAReloadKeepsItsPlace();
    testAReloadCanChangeLineEndings();
    testANewTextOfWholeCharacters();
    testATextThatArrivesInPieces();
    testLineEndings();
    testIndentation();
    testFragmentsThatEndInALongCharacter();
    testCursorsAndMarkedText();
    testViewsShareTheirText();
    testACursorStaysPutWhileAnotherViewIsTypedIn();
    testComposingInOneOfSeveralViews();
    testLineTableMatchesAList();
    testALongLineIsLaidOutInPlace();
    testWrappedScrollingKeepsItsPlace();
    testAScrollPositionComesBack();
}

} // namespace transom::checks
