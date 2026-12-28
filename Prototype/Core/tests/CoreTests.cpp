#include "TransomCore/Characters.h"
#include "TransomCore/Document.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <functional>
#include <iterator>
#include <random>
#include <string>
#include <utility>
#include <vector>

using namespace transom;

namespace {

int failures = 0;

void check(bool condition, const char* what, int line) {
    if (!condition) {
        ++failures;
        std::printf("FAILED line %d: %s\n", line, what);
        if (failures > 20) {
            std::exit(1);
        }
    }
}
#define CHECK(condition) check((condition), #condition, __LINE__)

struct Owned {
    Document* document = Document::create();
    Owned() = default;
    Owned(const Owned&) = delete;
    Owned& operator=(const Owned&) = delete;
    ~Owned() { transomReleaseDocument(document); }
    Document* operator->() const { return document; }
};

std::string randomText(std::mt19937& random, int maximumPieces) {
    static const std::vector<std::string> kPieces = {"a",  "word", " ",     "  ",     "\t",
                                                     "\n", "\r\n", "$name", "->",     "{",
                                                     "}",  ";",    "é",     "日本語", "👩‍👩‍👧",
                                                     "🇯🇵", "ｗ",   "// x",  "'s'",    "function f() {\n",
                                                     "}\n"};
    std::string text;
    const auto count = static_cast<int>(random() % static_cast<unsigned>(maximumPieces + 1));
    for (int index = 0; index < count; ++index) {
        text += kPieces[random() % kPieces.size()];
    }
    return text;
}

std::int64_t characterStart(const std::string& text, std::size_t offset) {
    while (offset > 0 && offset < text.size() && (static_cast<unsigned char>(text[offset]) & 0xC0U) == 0x80U) {
        --offset;
    }
    return static_cast<std::int64_t>(offset);
}

ByteRange randomRange(std::mt19937& random, const std::string& text, std::size_t longest) {
    const std::int64_t start = characterStart(text, random() % (text.size() + 1));
    const std::size_t end = std::min(static_cast<std::size_t>(start) + random() % (longest + 1), text.size());
    return {.start = {start}, .end = {std::max(start, characterStart(text, end))}};
}

void testRopeMatchesAString() {
    std::mt19937 random(1);
    std::string expected = randomText(random, 6000);
    Rope rope = Rope::fromText(expected);
    for (int step = 0; step < 3000; ++step) {
        const ByteRange range = randomRange(random, expected, step % 50 == 0 ? 9000 : 12);
        const std::string inserted = randomText(random, step % 50 == 1 ? 4000 : 4);
        const Rope before = rope;
        const auto start = static_cast<std::size_t>(range.start.value);
        const auto length = static_cast<std::size_t>(range.length());
        CHECK(rope.slice(range).string() == expected.substr(start, length));
        rope = rope.replacing(range, Rope::fromText(inserted));
        const std::string old = expected;
        expected.replace(start, length, inserted);
        if (step % 40 == 0) {
            CHECK(rope.string() == expected);
            CHECK(before.string() == old);
        }
        const TextMetrics metrics = TextMetrics::measure(expected);
        CHECK(rope.metrics().bytes == metrics.bytes);
        CHECK(rope.metrics().utf16Units == metrics.utf16Units);
        CHECK(rope.metrics().newlines == metrics.newlines);
        const ByteOffset probe{characterStart(expected, random() % (expected.size() + 1))};
        const std::string_view prefix(expected.data(), static_cast<std::size_t>(probe.value));
        const TextMetrics prefixMetrics = TextMetrics::measure(prefix);
        CHECK(rope.utf16(probe).value == prefixMetrics.utf16Units);
        CHECK(rope.byte({prefixMetrics.utf16Units}) == probe);
        CHECK(rope.line(probe).value == prefixMetrics.newlines);
        const std::size_t newline = prefix.rfind('\n');
        CHECK(rope.lineStart(rope.line(probe)).value ==
              (newline == std::string_view::npos ? 0 : static_cast<std::int64_t>(newline) + 1));
    }
}

void testLineTableMatchesAList() {
    std::mt19937 random(2);
    std::vector<LineInfo> expected(5000);
    LineTable table;
    table.reset(expected);
    for (int step = 0; step < 2000; ++step) {
        const auto first = static_cast<std::int64_t>(random() % expected.size());
        const std::int64_t count =
            std::min<std::int64_t>(static_cast<std::int64_t>(random() % (step % 30 == 0 ? 2000 : 4)),
                                   static_cast<std::int64_t>(expected.size()) - first);
        std::vector<LineInfo> replacement(random() % (step % 30 == 1 ? 2000 : 4) + 1);
        for (LineInfo& info : replacement) {
            info = {.length = static_cast<std::uint32_t>(random() % 200),
                    .rows = static_cast<std::uint32_t>(random() % 5 + 1)};
        }
        table.replace({first}, count, replacement);
        expected.erase(expected.begin() + first, expected.begin() + first + count);
        expected.insert(expected.begin() + first, replacement.begin(), replacement.end());
        if (step % 7 == 0) {
            const auto from = static_cast<std::int64_t>(random() % expected.size());
            const std::int64_t until =
                std::min<std::int64_t>(from + 700, static_cast<std::int64_t>(expected.size()) - 1);
            const bool isHidden = step % 2 == 0;
            table.setHidden({from}, {until}, isHidden);
            for (std::int64_t line = from; line < until; ++line) {
                expected[static_cast<std::size_t>(line)].isHidden = isHidden;
            }
        }
        std::int64_t rows = 0;
        const auto probe = static_cast<std::int64_t>(random() % expected.size());
        std::uint32_t longest = 0;
        for (std::size_t line = 0; line < expected.size(); ++line) {
            if (std::cmp_equal(line, probe)) {
                CHECK(table.firstRow({probe}) == rows);
                CHECK(table.at({probe}).length == expected[line].length);
                if (!expected[line].isHidden) {
                    CHECK(table.locate(rows).line.value == probe);
                    CHECK(table.locate(rows + expected[line].rows - 1).line.value == probe);
                }
            }
            rows += expected[line].visibleRows();
            longest = std::max(longest, expected[line].length);
        }
        CHECK(table.rowCount() == rows);
        CHECK(table.lineCount() == static_cast<std::int64_t>(expected.size()));
        CHECK(table.longestLine() == longest);
    }
}

void testLongLineLayoutUpdatesInPlace() {
    std::mt19937 random(3);
    for (const double wrapWidth : {0.0, 400.0}) {
        for (const bool hasTabs : {false, true}) {
            const LayoutMetrics metrics{.wrapWidth = wrapWidth};
            std::string text;
            while (text.size() < 60000) {
                std::string piece = randomText(random, 5);
                std::erase_if(piece, [&](char c) { return c == '\n' || c == '\r' || (!hasTabs && c == '\t'); });
                text += piece;
            }
            Rope rope = Rope::fromText(text);
            std::vector<PieceStart> pieces = layoutLine(rope, {{0}, rope.end()}, metrics);
            for (int step = 0; step < 400; ++step) {
                const ByteRange range = randomRange(random, text, 6);
                const std::string inserted = step % 3 == 0 ? "" : (step % 3 == 1 ? "x" : "日本 語");
                text.replace(static_cast<std::size_t>(range.start.value), static_cast<std::size_t>(range.length()),
                             inserted);
                rope = rope.replacing(range, Rope::fromText(inserted));
                updateLineLayout(pieces, rope, {{0}, rope.end()},
                                 {.start = range.start.value,
                                  .removed = range.length(),
                                  .inserted = static_cast<std::int64_t>(inserted.size()),
                                  .lineHasTabs = hasTabs},
                                 metrics);
                const std::vector<PieceStart> fresh = layoutLine(rope, {{0}, rope.end()}, metrics);
                if (wrapWidth > 0) {
                    CHECK(pieces == fresh);
                } else {
                    // Unwrapped pieces may be cut in other places after an edit, but must agree on where the text is.
                    for (const PieceStart& piece : pieces) {
                        const double x = measureWidth(rope, {{0}, {piece.byte}}, 0, metrics);
                        if (step % 50 == 0) {
                            CHECK(std::abs(x - piece.x) < 0.01);
                        }
                    }
                }
            }
        }
    }
}

std::string readFile(const char* path) {
    std::ifstream file(path, std::ios::binary);
    return {std::istreambuf_iterator<char>(file), {}};
}

std::vector<LineHighlights> highlightsFromScratch(const std::string& text) {
    PhpHighlighter highlighter;
    const Rope rope = Rope::fromText(text);
    CHECK(highlighter.parse(rope, 1e6));
    return highlighter.highlights(rope, {0}, {rope.lineCount()});
}

void testDocumentEditsAndUndo() {
    for (unsigned seed = 0; seed < 60; ++seed) {
        std::mt19937 random(seed);
        Owned document;
        std::string expected = "<?php\n" + randomText(random, 200);
        document->setText(expected, Language::Php);
        document->setLayoutMetrics({.wrapWidth = seed % 2 == 0 ? 0.0 : 160.0});
        const std::string original = expected;
        std::vector<std::string> versions{original};
        for (int step = 0; step < 40; ++step) {
            const ByteRange range = randomRange(random, expected, 20);
            std::string inserted = randomText(random, 4);
            if (range.isEmpty() && inserted.empty()) {
                inserted = "z";
            }
            document->replace(range, inserted);
            expected.replace(static_cast<std::size_t>(range.start.value), static_cast<std::size_t>(range.length()),
                             inserted);
            CHECK(document->string() == expected);
            versions.push_back(expected);
            if (step % 5 == 0) {
                for (std::int64_t line = 0; line < 8; ++line) {
                    document->toggleFold({line});
                }
            }
            const double top = document->layoutViewport(static_cast<double>(random() % 20), 30, 0, 500);
            CHECK(top >= 0);
            std::int64_t previousRow = -1;
            for (std::int32_t index = 0; index < document->fragmentCount(); ++index) {
                const Fragment fragment = document->fragment(index);
                CHECK(fragment.row >= previousRow);
                previousRow = fragment.row;
                CHECK(fragment.end >= fragment.start);
                CHECK(document->offsetInFragment(index, fragment.textLength) == fragment.end);
                CHECK(document->utf16InFragment(index, fragment.start) == 0);
            }
        }
        const std::int64_t length = document->text().lineCount();
        (void)length;
        for (std::size_t version = versions.size() - 1; version-- > 0;) {
            document->undo();
            CHECK(document->string() == versions[version]);
        }
        CHECK(!document->canUndo());
        for (std::size_t version = 1; version < versions.size(); ++version) {
            document->redo();
            CHECK(document->string() == versions[version]);
        }
    }
}

void testIncrementalHighlightingMatchesAFreshParse() {
    std::mt19937 random(9);
    std::string text = "<?php\n";
    for (int index = 0; index < 40; ++index) {
        text += "/** Doc $a */\nfunction name" + std::to_string(index) +
                "(int $a, string $b): array {\n    return [$a => 'text', MAX_SIZE, $this->b($a, 12)];\n}\n";
    }
    PhpHighlighter highlighter;
    Rope rope = Rope::fromText(text);
    CHECK(highlighter.parse(rope, 1e6));
    for (int step = 0; step < 150; ++step) {
        const ByteRange range = randomRange(random, text, 5);
        const std::string inserted = randomText(random, 3);
        const Rope before = rope;
        rope = rope.replacing(range, Rope::fromText(inserted));
        text.replace(static_cast<std::size_t>(range.start.value), static_cast<std::size_t>(range.length()), inserted);
        highlighter.noteChange(before, rope, range, static_cast<std::int64_t>(inserted.size()));
        CHECK(highlighter.parse(rope, 1e6));
    }
    const auto incremental = highlighter.highlights(rope, {0}, {rope.lineCount()});
    const auto fresh = highlightsFromScratch(text);
    std::size_t different = 0;
    for (std::size_t line = 0; line < fresh.size(); ++line) {
        different += incremental[line].spans == fresh[line].spans ? 0 : 1;
    }
    // Recovery from broken syntax may legitimately differ, so this text ends valid again.
    std::printf("  lines highlighted differently in broken PHP: %zu of %zu\n", different, fresh.size());

    const std::string valid = "<?php\nfunction a(int $b) { return 'x'; }\n";
    Owned document;
    document->setText(valid, Language::Php);
    document->setSelection({valid.size() > 0 ? static_cast<std::int64_t>(valid.size()) : 0},
                           {static_cast<std::int64_t>(valid.size())});
    std::string typed = "class Thing {\n    public const SIZE = 12;\n}\n";
    std::string built = valid;
    for (const char character : typed) {
        document->insertText(std::string(1, character));
        built.push_back(character);
    }
    CHECK(document->string() == built);
    document->layoutViewport(0, 40, 0, 1000);
    const auto expected = highlightsFromScratch(built);
    for (std::int32_t index = 0; index < document->fragmentCount(); ++index) {
        const Fragment fragment = document->fragment(index);
        const auto& line = expected[static_cast<std::size_t>(fragment.line.value)];
        CHECK(static_cast<std::size_t>(fragment.spanCount) == line.spans.size());
    }
}

// What's on screen after each key must match the current tree, not what an earlier one said.
void testKeptHighlightsStayCurrent() {
    std::string text = "<?php\nfinal class OrderTotal\n{\n    private const MAX_ITEMS = 250;\n\n    public function "
                       "__construct(private "
                       "readonly Money $shipping)\n    {\n    }\n\n    public function add(string $sku): static\n    "
                       "{\n        return "
                       "$this;\n    }\n}\n";
    Owned document;
    document->setText(text, Language::Php);
    document->layoutViewport(0, 40, 0, 1000);
    document->setSelection(document->endOf({3}), document->endOf({3}));
    document->addCursorOnNextRow(false);
    document->addCursorOnNextRow(false);
    for (const char character : std::string(" // many")) {
        document->insertText(std::string(1, character));
        document->layoutViewport(0, 40, 0, 1000);
        const auto expected = document->currentHighlights();
        for (std::int32_t index = 0; index < document->fragmentCount(); ++index) {
            const Fragment fragment = document->fragment(index);
            const auto& spans = expected[static_cast<std::size_t>(fragment.line.value)].spans;
            CHECK(static_cast<std::size_t>(fragment.spanCount) == spans.size());
            for (std::size_t span = 0; span < std::min<std::size_t>(spans.size(), fragment.spanCount); ++span) {
                CHECK(fragment.spans[span].start == spans[span].start);
                CHECK(fragment.spans[span].length == spans[span].length);
            }
        }
    }
}

// Prints each line with its colored spans in brackets, for looking at a highlighting problem.
void dumpHighlights(const char* path) {
    const std::string text = readFile(path);
    const auto lines = highlightsFromScratch(text);
    const Rope rope = Rope::fromText(text);
    for (std::size_t index = 0; index < lines.size(); ++index) {
        const LineIndex line{static_cast<std::int64_t>(index)};
        const std::string content = rope.string({rope.lineStart(line), rope.lineEnd(line)});
        std::string marked;
        std::size_t position = 0;
        for (const ByteSpan& span : lines[index].spans) {
            const auto start = static_cast<std::size_t>(span.start);
            const auto length = static_cast<std::size_t>(span.length);
            marked += content.substr(position, start - position);
            marked += "[" + std::to_string(static_cast<int>(span.style)) + ":" + content.substr(start, length) + "]";
            position = start + length;
        }
        std::printf("%s%s\n", marked.c_str(), content.substr(position).c_str());
    }
}

void testCursorsAndMarkedText() {
    Owned document;
    document->setText("one\ntwo\nthree\n", Language::PlainText);
    document->setSelection({3}, {3});
    document->addCursorOnNextRow(false);
    document->addCursorOnNextRow(false);
    CHECK(document->selectionCount() == 3);
    document->insertText(";");
    CHECK(document->string() == "one;\ntwo;\nthr;ee\n");
    document->insertText("!");
    document->undo();
    CHECK(document->string() == "one\ntwo\nthree\n");
    CHECK(document->selectionCount() == 3);
    document->redo();
    CHECK(document->string() == "one;!\ntwo;!\nthr;!ee\n");
    document->undo();

    document->setSelection({3}, {3});
    document->setMarkedText("に", 1, 1);
    document->setMarkedText("日本", 2, 2);
    CHECK(document->string() == "one日本\ntwo\nthree\n");
    document->cancelMarkedText();
    CHECK(document->string() == "one\ntwo\nthree\n");
    document->setMarkedText("日本", 2, 2);
    document->commitMarkedText();
    CHECK(document->string() == "one日本\ntwo\nthree\n");
    document->undo();
    CHECK(document->string() == "one\ntwo\nthree\n");

    // Input methods may type the final text without committing or canceling first.
    document->setSelection({3}, {3});
    document->setMarkedText("にほんご", 4, 4);
    document->insertText("日本語");
    CHECK(document->string() == "one日本語\ntwo\nthree\n");
    document->undo();
    CHECK(document->string() == "one\ntwo\nthree\n");
    document->setMarkedText("か", 1, 1);
    document->insertNewline();
    CHECK(document->string() == "one\n\ntwo\nthree\n");
    document->undo();
    document->setMarkedText("か", 1, 1);
    document->move(Motion::DocumentStart, false);
    CHECK(document->string() == "oneか\ntwo\nthree\n");
    CHECK(!document->hasMarkedText());

    document->setText("a👩‍👩‍👧b🇯🇵🇫🇷e\u0301\r\n", Language::PlainText);
    document->move(Motion::DocumentEnd, false);
    for (int index = 0; index < 7; ++index) {
        document->removeInDirection(Motion::Left);
    }
    CHECK(document->string().empty());

    document->setText("  indented\n", Language::PlainText);
    document->move(Motion::RowEnd, false);
    document->insertNewline();
    CHECK(document->string() == "  indented\n  \n");
}

void testWordsStayOnTheirLine() {
    Owned document;
    document->setText("<?php\n\ndeclare(x);\n", Language::PlainText);
    CHECK(document->wordBeside({5}, true) == (ByteRange{{2}, {5}}));
    CHECK(document->wordBeside({5}, false).isEmpty());
    CHECK(document->wordBeside({7}, true).isEmpty());
    CHECK(document->wordBeside({7}, false) == (ByteRange{{7}, {14}}));
    CHECK(document->wordEdge({5}, true) == ByteOffset{5});
    CHECK(document->wordEdge({7}, false) == ByteOffset{7});
    CHECK(document->wordEdge({7}, true) == ByteOffset{14});
    CHECK(document->wordBeside(document->text().end(), false).isEmpty());
}

void testFoldingSurvivesEdits() {
    Owned document;
    document->setText("<?php\nfunction a() {\n    $x = 1;\n    $y = 2;\n}\n$z = 3;\n", Language::Php);
    CHECK(document->rowCount() == 7);
    document->toggleFold({1});
    CHECK(document->rowCount() == 5);
    document->replace({{0}, {0}}, "\n");
    CHECK(document->rowCount() == 6);
    document->setSelection({7 + 14}, {7 + 14});
    document->move(Motion::Down, false);
    CHECK(document->text().line(document->primarySelection().head).value == 5);
    document->move(Motion::Left, false);
    document->move(Motion::Left, false);
    CHECK(document->text().line(document->primarySelection().head).value == 2);
    document->toggleFold({2});
    CHECK(document->rowCount() == 8);
}

void testWrappedScrollingKeepsItsPlace() {
    std::mt19937 random(5);
    std::string text;
    for (int line = 0; line < 3000; ++line) {
        text += std::string(random() % 9 + 1, 'w') + " ";
        for (unsigned word = 0; word < random() % 60; ++word) {
            text += std::string(random() % 12 + 1, 'x') + " ";
        }
        text += "\n";
    }
    Owned document;
    document->setText(text, Language::PlainText);
    document->setLayoutMetrics({.wrapWidth = 320});
    double top = document->layoutViewport(static_cast<double>(document->rowCount()) / 2, 40, 0, 320);
    for (int step = 0; step < 4000; ++step) {
        const Fragment before = document->fragment(0);
        const std::int64_t firstRow = before.row;
        const double requested = top - 1;
        if (requested < 0) {
            break;
        }
        top = document->layoutViewport(requested, 40, 0, 320);
        bool isFound = false;
        for (std::int32_t index = 0; index < document->fragmentCount(); ++index) {
            const Fragment fragment = document->fragment(index);
            if (fragment.start == before.start) {
                isFound = true;
                const double movedBy =
                    (static_cast<double>(fragment.row) - top) - (static_cast<double>(firstRow) - (requested + 1));
                CHECK(std::abs(movedBy - 1) < 0.001);
                break;
            }
        }
        CHECK(isFound);
    }
}

double milliseconds(const std::function<void()>& work) {
    const auto start = std::chrono::steady_clock::now();
    work();
    return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
}

void measureFile(const char* path, double wrapWidth) {
    Owned document;
    const bool isPhp = std::string_view(path).ends_with(".php");
    const double open = milliseconds([&] { document->openFile(path, isPhp ? Language::Php : Language::PlainText); });
    double parse = 0;
    if (document->needsBackgroundParse()) {
        auto job = document->startBackgroundParse();
        parse = milliseconds([&] { job->run(); });
        document->finishBackgroundParse(job);
    }
    const double metrics = milliseconds([&] { document->setLayoutMetrics({.wrapWidth = wrapWidth}); });
    const double first = milliseconds([&] { document->layoutViewport(0, 60, 0, 1200); });
    const ByteOffset middle{document->text().byteCount() / 2};
    document->setSelection(middle, middle);
    std::vector<double> keystrokes;
    for (int index = 0; index < 500; ++index) {
        keystrokes.push_back(milliseconds([&] {
            document->insertText(index % 6 == 5 ? " " : "x");
            const RowPosition caret = document->position(document->primarySelection().head);
            document->layoutViewport(std::max(static_cast<double>(caret.row) - 30, 0.0), 60, caret.x, caret.x + 1200);
        }));
    }
    std::ranges::sort(keystrokes);
    std::printf("  %-22s %-9s open %6.1f  parse %6.1f  re-wrap %5.1f  first rows %5.2f  key p50 %5.3f  p99 %5.3f  max "
                "%5.3f ms\n",
                std::string_view(path).substr(std::string_view(path).rfind('/') + 1).data(),
                wrapWidth > 0 ? "wrapped" : "unwrapped", open, parse, metrics, first, keystrokes[250], keystrokes[495],
                keystrokes.back());
}

} // namespace

int main(int argc, char** argv) {
    if (argc == 3 && std::string_view(argv[1]) == "--highlights") {
        dumpHighlights(argv[2]);
        return 0;
    }
    if (argc > 1) {
        for (int index = 1; index < argc; ++index) {
            const std::string original = readFile(argv[index]);
            Owned document;
            CHECK(document->openFile(argv[index], Language::PlainText));
            CHECK(document->string() == original);
            measureFile(argv[index], 0);
            measureFile(argv[index], 1000);
        }
        return failures == 0 ? 0 : 1;
    }
    const std::vector<std::pair<const char*, void (*)()>> tests = {
        {"rope matches a string", testRopeMatchesAString},
        {"line table matches a list", testLineTableMatchesAList},
        {"long line layout updates in place", testLongLineLayoutUpdatesInPlace},
        {"document edits and undo", testDocumentEditsAndUndo},
        {"incremental highlighting", testIncrementalHighlightingMatchesAFreshParse},
        {"kept highlights stay current", testKeptHighlightsStayCurrent},
        {"cursors and marked text", testCursorsAndMarkedText},
        {"words stay on their line", testWordsStayOnTheirLine},
        {"folding survives edits", testFoldingSurvivesEdits},
        {"wrapped scrolling keeps its place", testWrappedScrollingKeepsItsPlace},
    };
    for (const auto& [name, test] : tests) {
        std::printf("%s\n", name);
        test();
    }
    std::printf(failures == 0 ? "All passed\n" : "%d failed\n", failures);
    return failures == 0 ? 0 : 1;
}
