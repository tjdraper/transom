#include "Checks.h"
#include "OpenedText.h"

#include <algorithm>
#include <cstdint>
#include <functional>
#include <random>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace transom::checks {

namespace {

// Folds from 2 to 9, from 4 to 8, and from 5 to 7.
constexpr std::string_view kCode = "<?php\n"
                                   "class Cart\n"
                                   "{\n"
                                   "    public function total() {\n"
                                   "        foreach ($this->lines as $line) {\n"
                                   "            $sum += $line;\n"
                                   "        }\n"
                                   "    }\n"
                                   "}\n"
                                   "$cart = new Cart();\n";

LineIndex number(std::int64_t line) {
    return {line - 1};
}

void testWhatFolds() {
    const OpenedText opened(std::string(kCode), "php");
    DocumentView& view = *opened.view;
    check(opened.shown() == "1 2 3 4 5 6 7 8 9 10 11", "nothing is folded at first");
    check(view.fragment(2).canFold && view.fragment(3).canFold && !view.fragment(5).canFold, "what could be");

    view.toggleFold(number(4), false);
    check(opened.shown() == "1 2 3 4 8 9 10 11" && view.rowCount() == 8, "a method");
    check(view.fragment(3).isFolded, "its line says so");
    view.toggleFold(number(3), false);
    check(opened.shown() == "1 2 3 9 10 11", "the class around it");
    view.toggleFold(number(3), false);
    check(opened.shown() == "1 2 3 4 8 9 10 11", "the method is still folded");
    view.toggleFold(number(4), false);

    opened.putCursor(opened.place("$sum"));
    view.foldAtCursors(false);
    check(opened.shown() == "1 2 3 4 5 7 8 9 10 11", "the block the cursor is in");
    check(view.primarySelection().head == opened.place("\n            $sum"), "and the cursor comes out of it");
    view.foldAtCursors(false);
    check(opened.shown() == "1 2 3 4 8 9 10 11", "then the one around it");
    view.unfoldAtCursors(false);
    check(opened.shown() == "1 2 3 4 5 7 8 9 10 11", "opened again");
    view.unfoldAtCursors(true);
    view.foldAll();
    check(opened.shown() == "1 2 3 9 10 11", "everything");
    view.unfoldAll();
    check(opened.shown() == "1 2 3 4 5 6 7 8 9 10 11" && !view.hasFolds(), "and all of it opened");
}

void testMovingPastAFold() {
    const OpenedText opened(std::string(kCode), "php");
    DocumentView& view = *opened.view;
    view.toggleFold(number(4), false);
    const ByteOffset end = opened.place("\n        foreach");
    const ByteOffset closing = opened.place("    }\n}");
    opened.putCursor(end);
    view.move(Motion::Right, false);
    check(view.primarySelection().head == closing, "right goes to the next line that shows");
    view.move(Motion::Left, false);
    check(view.primarySelection().head == end, "and left comes back");
    view.move(Motion::Down, false);
    check(opened.document->lineOf(view.primarySelection().head) == number(8), "down");
    view.move(Motion::Up, false);
    check(opened.document->lineOf(view.primarySelection().head) == number(4), "up");

    const ByteOffset hidden = opened.place("$sum");
    check(view.position(hidden).row == 3, "what's hidden is at the line it's folded into");
    check(view.unfoldAround(hidden) && !view.unfoldAround(hidden), "showing a place opens it");
    check(opened.shown() == "1 2 3 4 5 6 7 8 9 10 11", "and it shows");
}

void testEditingAroundAFold() {
    const auto folded = [](const std::function<void(const OpenedText&)>& act) {
        const OpenedText opened(std::string(kCode), "php");
        opened.view->toggleFold(number(4), false);
        act(opened);
        return opened.shown();
    };
    const auto insert = [](std::string_view before, const std::string& text) {
        return [=](const OpenedText& opened) {
            opened.putCursor(opened.place(before));
            opened.view->insertText(text);
        };
    };
    check(folded(insert("class", "// one\n// two\n")) == "1 2 3 4 5 6 10 11 12 13", "lines above it");
    check(folded(insert("    public", "\n")) == "1 2 3 4 5 9 10 11 12", "a line right above it");
    check(folded(insert("total", "grand")) == "1 2 3 4 8 9 10 11", "typing in its line");
    check(folded(insert("\n        foreach", "\n")) == "1 2 3 4 5 6 7 8 9 10 11 12", "a line at its edge opens it");
    check(folded(insert("$sum", "$x;\n")) == "1 2 3 4 9 10 11 12", "a change inside it, as from another program");
    check(folded(insert("$cart", "\n")) == "1 2 3 4 8 9 10 11 12", "a line below it");
    check(folded([](const OpenedText& opened) {
              opened.putCursor(opened.place("    }\n}"));
              opened.view->removeBackward();
          }) == "1 2 3 4 5 6 7 8 9 10",
          "joining what's below to it opens it");
    check(folded([](const OpenedText& opened) { opened.document->convertLineEndings(LineEnding::CrLf); }) ==
              "1 2 3 4 8 9 10 11",
          "other line endings");
}

void testAFoldedLineIsOneLine() {
    const std::string body = "    public function total() {\n        foreach ($this->lines as $line) {\n"
                             "            $sum += $line;\n        }\n";
    const auto edited = [&](const std::function<void(DocumentView&)>& act) {
        const OpenedText opened(std::string(kCode), "php");
        opened.view->toggleFold(number(4), false);
        opened.putCursor(opened.place("total"));
        act(*opened.view);
        std::string text = opened.document->string();
        const std::string lines = opened.shown();
        opened.view->undo();
        check(opened.document->string() == kCode, "undone to the last byte");
        return std::pair(text, lines);
    };
    const std::string code(kCode);
    const std::size_t start = code.find(body);
    const std::string without = std::string(code).erase(start, body.size());
    check(edited([](DocumentView& view) { view.removeLines(); }).first == without, "removing it");
    const auto movedDown = edited([](DocumentView& view) { view.moveLines(false); });
    check(movedDown.first == std::string(without).insert(start + std::string_view("    }\n").size(), body),
          "moving it down");
    check(movedDown.second == "1 2 3 4 5 9 10 11", "it's still folded");
    const auto movedUp = edited([](DocumentView& view) { view.moveLines(true); });
    check(movedUp.first == std::string(without).insert(start - 2, body) && movedUp.second == "1 2 3 7 8 9 10 11",
          "moving it up");
    check(edited([](DocumentView& view) { view.duplicate(); }).first == std::string(code).insert(start, body),
          "duplicating it");
    const OpenedText opened(std::string(kCode), "php");
    opened.view->toggleFold(number(4), false);
    opened.putCursor(opened.place("total"));
    check(opened.view->copiedText() == body, "copying it");
}

void testFoldsComeBack() {
    const OpenedText opened(std::string(kCode), "php");
    opened.view->toggleFold(number(4), false);
    const std::vector<LineIndex> lines = opened.view->foldedLines();
    opened.document->setText(std::string(kCode));
    for (const LineIndex line : lines) {
        opened.view->restoreFold(line);
    }
    opened.view->restoreFold(number(6));
    opened.view->restoreFold(number(99));
    check(opened.view->foldedLines().size() == 3, "they're kept while they wait");
    opened.document->highlight(Language::withId("php"));
    check(opened.shown() == "1 2 3 4 8 9 10 11", "once the text is parsed, those that are still there");
}

void testAMatchInAFoldOnAWrappedLine() {
    std::string text(kCode);
    text.insert(text.find("$line;"), "$needle_with_a_name + $another_with_a_long_name + ");
    const OpenedText opened(text, "php");
    LayoutMetrics metrics;
    metrics.wrapWidth = 30 * metrics.cellWidth;
    opened.view->setLayoutMetrics(metrics);
    opened.view->foldAll();
    opened.find({.text = "another"});
    opened.layOut();
    const std::int64_t rows = opened.view->rowCount();
    check(opened.view->goToMatch(false) == SearchStep::Found && opened.selected() == "another", "it's found");
    opened.layOut();
    check(opened.view->rowCount() > rows, "what hid it is open");
    const ByteOffset found = opened.view->match(0).start;
    const RowPosition place = opened.view->position(found);
    bool isShown = false;
    for (std::int32_t index = 0; index < opened.view->fragmentCount(); ++index) {
        const Fragment fragment = opened.view->fragment(index);
        isShown = isShown || (fragment.row == place.row && fragment.start <= found && found < fragment.end);
    }
    check(isShown, "it's on the row it says it's on");
    check(place.x >= 12 * metrics.cellWidth, "which is indented like its line");
}

// Folds, edits, and moves at random, with the rows compared with counting them one by one.
void testRowsAtRandom(double wrapWidth) {
    std::mt19937 random(11); // NOLINT(bugprone-random-generator-seed)
    std::string text;
    for (int copy = 0; copy < 30; ++copy) {
        text += kCode;
    }
    const OpenedText opened(text, "php");
    DocumentView& view = *opened.view;
    LayoutMetrics metrics;
    metrics.wrapWidth = wrapWidth;
    view.setLayoutMetrics(metrics);
    for (int step = 0; step < 400; ++step) {
        const std::string now = opened.document->string();
        const ByteRange range = randomRange(random, now, step % 20 == 0 ? 200 : 5);
        view.setSelection(range.start, range.end);
        switch (random() % 9) {
        case 0:
        case 1:
        case 2:
            view.toggleFold(opened.document->lineOf(range.start), random() % 2 == 0);
            break;
        case 3:
            view.insertText("{\n$a = 1;\n}\n");
            break;
        case 4:
            view.removeBackward();
            break;
        case 5:
            view.undo();
            break;
        case 6:
            view.foldAtCursors(false);
            break;
        case 7:
            view.moveLines(random() % 2 == 0);
            break;
        default:
            view.unfoldAround(range.start);
            break;
        }
        opened.layOut();
        view.scrollTo(opened.document->lineOf(range.start), 0);
        opened.layOut();
        // Everything has to be exact to be compared.
        for (std::int64_t top = 0; top < view.rowCount(); top += 40) {
            view.layoutViewport(static_cast<double>(top), 50, 0, 1000);
        }
        std::int64_t row = 0;
        std::int64_t before = -1;
        for (std::int64_t top = 0; top < view.rowCount(); ++top) {
            const LineIndex line = opened.document->lineOf(view.offsetAt(top, 0));
            check(line.value >= before, "rows are in order");
            if (line.value > before) {
                check(view.position(opened.document->startOf(line)).row == row, "the first row of a line");
            }
            before = line.value;
            ++row;
        }
        check(before == opened.document->lines() - 1 ||
                  view.position(opened.document->text().endOffset()).row == view.rowCount() - 1,
              "the last row");
    }
}

void testGuides() {
    const OpenedText opened("<?php\nif (1) {\n    if (2) {\n\n        a();\n    }\n\n}\n\nb();\n", "php");
    opened.layOut();
    std::string guides;
    for (std::int32_t index = 0; index < opened.view->fragmentCount(); ++index) {
        guides += std::to_string(opened.view->fragment(index).guides);
    }
    check(guides == "00122110000", "found " + guides);
}

void testWrappedRowsAreIndented() {
    const OpenedText opened("        one two three four five six\nshort\n");
    LayoutMetrics metrics;
    metrics.wrapWidth = 20 * metrics.cellWidth;
    opened.view->setLayoutMetrics(metrics);
    opened.layOut();
    const Fragment second = opened.view->fragment(1);
    check(second.x == 8 * metrics.cellWidth && !second.startsLine, "below the code above it");
    check(opened.view->position(second.start).x == second.x, "where a cursor at its start is");
    check(opened.view->offsetAt(1, 0) == second.start, "a click in front of it");
    opened.document->setText(std::string(std::size_t{40} << 20U, 'x'));
    opened.view->setLayoutMetrics(metrics);
    check(!opened.view->isWrapped() && opened.view->rowCount() == 1, "a line that's far too long");
}

} // namespace

void testFolding() {
    testWhatFolds();
    testMovingPastAFold();
    testEditingAroundAFold();
    testAFoldedLineIsOneLine();
    testFoldsComeBack();
    testAMatchInAFoldOnAWrappedLine();
    testRowsAtRandom(0);
    testRowsAtRandom(160);
    testGuides();
    testWrappedRowsAreIndented();
}

} // namespace transom::checks
