#include "Checks.h"
#include "TransomCore/Document.h"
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
};
using Owned = std::unique_ptr<Document, Release>;

Owned documentWith(std::string text) {
    Owned document(Document::create());
    document->setText(std::move(text));
    document->readFormat();
    return document;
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

void checkFragments(const Document& document) {
    std::int64_t previousRow = -1;
    for (std::int32_t index = 0; index < document.fragmentCount(); ++index) {
        const Fragment fragment = document.fragment(index);
        check(fragment.row >= previousRow, "rows are in order");
        previousRow = fragment.row;
        check(document.offsetInFragment(index, fragment.textLength) == fragment.end, "a fragment's end");
        check(document.utf16InFragment(index, fragment.start) == 0, "a fragment's start");
    }
}

void testEditsUndoAndPendingChanges() {
    for (unsigned seed = 0; seed < 60; ++seed) {
        std::mt19937 random(seed);
        std::string expected = randomText(random, 200);
        const Owned document = documentWith(expected);
        document->setLayoutMetrics({.wrapWidth = seed % 2 == 0 ? 0.0 : 160.0});
        std::string shared = expected;
        std::vector<std::string> versions{expected};
        for (int step = 0; step < 40; ++step) {
            const ByteRange range = randomRange(random, expected, 20);
            std::string inserted = randomText(random, 4);
            if (range.isEmpty() && inserted.empty()) {
                inserted = "z";
            }
            document->replace(range, inserted);
            replaceIn(expected, range, inserted);
            check(document->string() == expected, "text after an edit");
            takePendingChanges(*document, shared);
            check(shared == expected, "pending changes make the same text");
            versions.push_back(expected);
            check(document->layoutViewport(static_cast<double>(random() % 20), 30, 0, 500) >= 0, "the top row");
            checkFragments(*document);
        }
        for (std::size_t version = versions.size() - 1; version-- > 0;) {
            document->undo();
            check(document->string() == versions[version], "text after undo");
        }
        check(!document->canUndo(), "nothing left to undo");
        for (std::size_t version = 1; version < versions.size(); ++version) {
            document->redo();
            check(document->string() == versions[version], "text after redo");
        }
        takePendingChanges(*document, shared);
        check(shared == expected, "undo and redo are pending changes too");
    }
}

void testChangesFromElsewhere() {
    for (unsigned seed = 0; seed < 60; ++seed) {
        std::mt19937 random(seed);
        std::string text = randomText(random, 200);
        const Owned document = documentWith(text);
        for (int step = 0; step < 20; ++step) {
            const std::string before = text;
            const ByteRange first = randomRange(random, text, 10);
            const std::string rest = text.substr(static_cast<std::size_t>(first.end.value));
            ByteRange second = randomRange(random, rest, 10);
            second = {.start = second.start + first.end.value, .end = second.end + first.end.value};
            const std::string one = randomText(random, 3) + "x";
            const std::string two = randomText(random, 3);
            document->setSelection(second.start, second.end);

            document->addArriving(first, one);
            document->addArriving(second, two);
            document->applyArriving();

            replaceIn(text, second, two);
            replaceIn(text, first, one);
            check(document->string() == text, "text after changes from elsewhere");
            check(document->pendingChangeCount() == 0, "they aren't sent back");
            document->undo();
            check(document->string() == before, "they're undone as one step");
            document->redo();
            check(document->string() == text, "and redone");
            document->clearPendingChanges();
        }
    }
}

void testACursorStaysWithItsText() {
    const Owned document = documentWith("one\ntwo\nthree\n");
    document->setSelection({4}, {7});
    document->addArriving({.start = {0}, .end = {3}}, "first");
    document->addArriving({.start = {8}, .end = {13}}, "3");
    document->applyArriving();
    const SelectionSpan moved = document->primarySelection();
    check(document->string() == "first\ntwo\n3\n", "both changes were made");
    check(moved.anchor == ByteOffset{6} && moved.head == ByteOffset{9}, "the same word is still selected");

    document->setSelection({1}, {1});
    document->replaceFromElsewhere("first\nzwei\n3\n");
    check(document->string() == "first\nzwei\n3\n", "a whole new text");
    check(document->primarySelection().head == ByteOffset{1}, "the cursor before the change stays");
    document->undo();
    check(document->string() == "first\ntwo\n3\n", "undone in one step");
}

void testANewTextOfWholeCharacters() {
    for (unsigned seed = 0; seed < 300; ++seed) {
        std::mt19937 random(seed);
        const Owned document = documentWith(randomText(random, 6));
        const std::string next = randomText(random, 6);
        document->replaceFromElsewhere(next);
        check(document->string() == next, "a whole new text, byte for byte");
        const ByteOffset head = document->primarySelection().head;
        check(characterStart(next, static_cast<std::size_t>(head.value)) == static_cast<std::size_t>(head.value),
              "the cursor is between characters");
    }
}

void testATextThatArrivesInPieces() {
    const Owned document = documentWith("one\ntw");
    document->append("o\nthree");
    document->append("\n");
    check(document->string() == "one\ntwo\nthree\n", "the pieces together");
    check(document->lines() == 4, "their lines");
    check(!document->canUndo() && document->pendingChangeCount() == 0, "arriving isn't an edit");
}

void testLineEndings() {
    const Owned windows = documentWith("one\r\ntwo\r\n");
    check(windows->lineEnding() == LineEnding::CrLf, "Windows line endings are noticed");
    windows->setSelection({3}, {3});
    windows->insertNewline();
    windows->paste("a\nb\r\nc\rd");
    check(windows->string() == "one\r\na\r\nb\r\nc\r\nd\r\ntwo\r\n", "what's typed and pasted uses them");

    const Owned mixed = documentWith("one\r\ntwo\nthree\r\nfour\n");
    std::string shared = mixed->string();
    mixed->setSelection({5}, {7});
    mixed->convertLineEndings(LineEnding::CrLf);
    check(mixed->string() == "one\r\ntwo\r\nthree\r\nfour\r\n", "converted to Windows endings");
    mixed->convertLineEndings(LineEnding::Lf);
    check(mixed->string() == "one\ntwo\nthree\nfour\n", "and to Unix endings");
    check(mixed->selectedText() == "tw", "the selection stays on its text");
    takePendingChanges(*mixed, shared);
    check(shared == mixed->string(), "converting is a pending change");
    mixed->undo();
    mixed->undo();
    check(mixed->string() == "one\r\ntwo\nthree\r\nfour\n", "undo brings back the mixed ones");
    check(documentWith("")->lineEnding() == LineEnding::Lf, "an empty file has Unix endings");
}

void testIndentation() {
    const Owned tabs = documentWith("a {\n\tb\n\t\tc\n}\n");
    check(tabs->indentation().usesTabs, "tabs are noticed");
    const Owned two = documentWith("a:\n  b:\n    c\n  d\n");
    check(!two->indentation().usesTabs && two->indentation().columns == 2, "two spaces are noticed");
    two->setSelection({1}, {1});
    two->insertIndent();
    check(two->string().starts_with("a :\n"), "Tab reaches the next stop");
    const Owned plain = documentWith("a\nb\n");
    check(!plain->indentation().usesTabs && plain->indentation().columns == 4, "four spaces without a clue");
}

void testCursorsAndMarkedText() {
    const Owned document = documentWith("one\ntwo\nthree\n");
    document->setSelection({3}, {3});
    document->addCursorOnNextRow(false);
    document->addCursorOnNextRow(false);
    document->insertText(";");
    document->insertText("!");
    check(document->string() == "one;!\ntwo;!\nthr;!ee\n", "typing at every cursor");
    document->undo();
    check(document->string() == "one\ntwo\nthree\n", "typing is undone as one step");
    check(document->selectionCount() == 3, "undo brings the cursors back");

    std::string shared = document->string();
    document->clearPendingChanges();
    document->setSelection({3}, {3});
    document->setMarkedText("に", 1, 1);
    document->setMarkedText("日本", 2, 2);
    check(document->string() == "one日本\ntwo\nthree\n", "text being composed");
    document->cancelMarkedText();
    check(document->string() == "one\ntwo\nthree\n", "composing canceled");
    document->setMarkedText("にほんご", 4, 4);
    document->insertText("日本語");
    check(document->string() == "one日本語\ntwo\nthree\n", "composed text replaced by the final text");
    takePendingChanges(*document, shared);
    check(shared == document->string(), "composing leaves the right pending changes");
    document->undo();
    check(document->string() == "one\ntwo\nthree\n", "the composed text is one undo step");

    const Owned clusters = documentWith("a👩‍👩‍👧b🇯🇵🇫🇷e\u0301\r\n");
    clusters->move(Motion::DocumentEnd, false);
    for (int index = 0; index < 7; ++index) {
        clusters->removeInDirection(Motion::Left);
    }
    check(clusters->string().empty(), "deleting takes whole characters");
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
            info = {.length = static_cast<std::uint32_t>(random() % 200),
                    .rows = static_cast<std::uint32_t>((random() % 5) + 1)};
        }
        table.replace({first}, count, replacement);
        expected.erase(expected.begin() + first, expected.begin() + first + count);
        expected.insert(expected.begin() + first, replacement.begin(), replacement.end());

        std::int64_t rows = 0;
        const auto probe = static_cast<std::int64_t>(random() % expected.size());
        std::uint32_t longest = 0;
        for (std::size_t line = 0; line < expected.size(); ++line) {
            if (std::cmp_equal(line, probe)) {
                check(table.firstRow({probe}) == rows, "a line's first row");
                check(table.at({probe}).length == expected[line].length, "a line's length");
                check(table.locate(rows).line.value == probe, "the line at its first row");
                check(table.locate(rows + expected[line].rows - 1).line.value == probe, "the line at its last row");
            }
            rows += expected[line].rows;
            longest = std::max(longest, expected[line].length);
        }
        check(table.rowCount() == rows, "how many rows");
        check(table.lineCount() == static_cast<std::int64_t>(expected.size()), "how many lines");
        check(table.longestLine() == longest, "the longest line");
    }
}

void testALongLineIsLaidOutInPlace() {
    // The same edits on every run, so a failure can be found again.
    std::mt19937 random(3); // NOLINT(bugprone-random-generator-seed)
    static constexpr std::array<const char*, 3> kInsertions = {"", "x", "日本 語"};
    for (const double wrapWidth : {0.0, 400.0}) {
        const LayoutMetrics metrics{.wrapWidth = wrapWidth};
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
                              .inserted = static_cast<std::int64_t>(inserted.size()),
                              .lineHasTabs = true},
                             metrics);
            if (wrapWidth > 0) {
                check(pieces == layoutLine(rope, line, metrics), "wrapped rows after an edit");
            } else if (step % 50 == 0) {
                // They may be cut in other places after an edit, but have to agree on where the text is.
                for (const PieceStart& piece : pieces) {
                    const double x = measureWidth(rope, {.start = {0}, .end = {piece.byte}}, 0, metrics);
                    check(std::abs(x - piece.x) < 0.01, "where a piece starts");
                }
            }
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
    const Owned document = documentWith(text);
    document->setLayoutMetrics({.wrapWidth = 320});
    double top = document->layoutViewport(static_cast<double>(document->rowCount()) / 2, 40, 0, 320);
    for (int step = 0; step < 2000 && top >= 1; ++step) {
        const Fragment before = document->fragment(0);
        const double previousTop = top;
        top = document->layoutViewport(top - 1, 40, 0, 320);
        bool isFound = false;
        for (std::int32_t index = 0; index < document->fragmentCount() && !isFound; ++index) {
            const Fragment fragment = document->fragment(index);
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
    const Owned document = documentWith(text);
    document->scrollTo({120}, 0.5);
    check(document->anchoredTopRow() == 120.5, "scrolled to a line");
    document->layoutViewport(document->anchoredTopRow(), 30, 0, 500);
    check(document->topLine() == LineIndex{120} && document->rowInTopLine() == 0.5, "and it says so");
    document->scrollTo({9000}, 0);
    check(document->topLine() == LineIndex{500}, "a line past the end is the last one");
}

} // namespace

void testDocuments() {
    testEditsUndoAndPendingChanges();
    testChangesFromElsewhere();
    testACursorStaysWithItsText();
    testANewTextOfWholeCharacters();
    testATextThatArrivesInPieces();
    testLineEndings();
    testIndentation();
    testCursorsAndMarkedText();
    testLineTableMatchesAList();
    testALongLineIsLaidOutInPlace();
    testWrappedScrollingKeepsItsPlace();
    testAScrollPositionComesBack();
}

} // namespace transom::checks
