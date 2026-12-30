#include "Checks.h"
#include "TransomCore/ArrivingText.h"
#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <random>
#include <string>
#include <vector>

using namespace transom;
using namespace transom::checks;

namespace {

// Answers as the runner does, with at most `longest` bytes.
struct Runner {
    std::string text;
    std::size_t longest = 0;

    struct Answer {
        ByteOffset start;
        LineIndex line;
        Rope piece;
    };

    [[nodiscard]] Answer read(const TextPiece& asked) const {
        auto start = static_cast<std::size_t>(asked.start.value);
        if (asked.isByLine) {
            start = static_cast<std::size_t>(Rope::fromText(text).lineStart(asked.line).value);
        }
        start = characterStart(text, start);
        std::size_t end = std::min({start + static_cast<std::size_t>(asked.length), start + longest, text.size()});
        end = characterStart(text, end);
        if (end <= start && start < text.size()) {
            end = start + 1;
            while (characterStart(text, end) != end) {
                ++end;
            }
        }
        const auto newlines = std::count(text.begin(), text.begin() + static_cast<std::ptrdiff_t>(start), '\n');
        return {
            .start = byteOffset(start), .line = {newlines}, .piece = Rope::fromText(text.substr(start, end - start))};
    }
};

// Everything that's shown has to be in the text, in its own row, whichever pieces are here.
void checkShown(const DocumentView& view, const Rope& whole) {
    std::int64_t previous = -1;
    for (std::int32_t index = 0; index < view.fragmentCount(); ++index) {
        const Fragment fragment = view.fragment(index);
        check(fragment.row >= previous, "rows are in order");
        previous = fragment.row;
        if (fragment.start == fragment.end) {
            continue;
        }
        check(whole.line(fragment.start) == fragment.line, "a line's own text is in its row");
        check(fragment.end <= whole.lineEnd(fragment.line), "and no more than that");
    }
}

void testPiecesInAnyOrder() {
    // The same pieces on every run, so a failure can be found again.
    std::mt19937 random(5); // NOLINT(bugprone-random-generator-seed)
    for (int round = 0; round < 120; ++round) {
        std::string text = randomText(random, 3000);
        if (round % 5 == 0) {
            std::ranges::replace(text, '\n', ' ');
        }
        const Runner runner{.text = text, .longest = 1 + (random() % 900)};
        const Rope whole = Rope::fromText(text);
        const Rope beginning = whole.slice({.start = {0}, .end = byteOffset(characterStart(text, random() % 200))});
        ArrivingText arriving(whole.byteCount(), whole.lineCount(), beginning);
        Document* document = Document::create();
        DocumentView* view = DocumentView::create(document);
        view->setLayoutMetrics({.wrapWidth = round % 3 == 0 ? 200.0 : 0.0});
        document->showText(arriving.text());
        const std::int64_t rows = view->rowCount();
        std::vector<TextPiece> asked;
        for (int step = 0; !arriving.isWhole() && step < 100000; ++step) {
            if (random() % 8 == 0) {
                const LineIndex line{
                    static_cast<std::int64_t>(random() % static_cast<std::uint64_t>(whole.lineCount()))};
                view->scrollTo(line, 0);
                arriving.want(line);
            }
            for (TextPiece piece = arriving.next(); piece.isNeeded; piece = arriving.next()) {
                asked.push_back(piece);
            }
            check(!asked.empty(), "something is always asked for until all of it is here");
            const auto answered = asked.begin() + static_cast<std::ptrdiff_t>(random() % asked.size());
            const Runner::Answer answer = runner.read(*answered);
            const ByteRange range{.start = answer.start, .end = answer.start + answer.piece.byteCount()};
            check(arriving.take(*answered, answer.start, answer.line, whole.byteCount(), answer.piece),
                  "a right piece");
            asked.erase(answered);
            document->takeArrived(arriving.text(), range);

            check(document->lines() == whole.lineCount(), "how many lines there are never changes");
            check(arriving.text().string(range) == whole.string(range), "the piece is in its place");
            check(arriving.beginning().string() ==
                      text.substr(0, static_cast<std::size_t>(arriving.beginning().byteCount())),
                  "the beginning");
            if (view->rowCount() != rows) {
                check(round % 3 == 0, "the rows of lines that aren't wrapped never change");
            }
            view->layoutViewport(view->anchoredTopRow(), 20, 0, 600);
            checkShown(*view, whole);
        }
        check(document->string() == text, "all of it");
        const LineIndex line = whole.line(byteOffset(text.size() / 2));
        check(arriving.text().lineStart(line) == whole.lineStart(line), "where a line starts, at last");
        check(view->rowCount() >= whole.lineCount(), "every line has a row");
        transomReleaseDocumentView(view);
        transomReleaseDocument(document);
    }
}

void testWhatIsMissingSaysSo() {
    ArrivingText arriving(20, 5, Rope::fromText("one\ntw"));
    const Rope text = arriving.text();
    check(!text.arrivedLine({0}).isCut && text.arrivedLine({0}).isStarted, "a line that's all here");
    check(text.arrivedLine({1}).isCut && text.arrivedLine({1}).isStarted, "one whose end isn't");
    check(text.arrivedLine({1}).range == ByteRange{.start = {4}, .end = {6}}, "what's here of it");
    check(!text.arrivedLine({3}).isStarted && text.arrivedLine({3}).range.isEmpty(), "one that hasn't come");
    check(text.isMissingIn({.start = {5}, .end = {8}}) && !text.isMissingIn({.start = {0}, .end = {6}}),
          "what's missing");
    check(text.string({.start = {4}, .end = {8}}) == "tw  ", "it reads as spaces");

    // The first is on its way already, so the line isn't asked for until that's here without it.
    const TextPiece first = arriving.next();
    arriving.want({3});
    check(!first.isByLine && !arriving.next().isNeeded, "a line that's on its way");
    check(arriving.take(first, {6}, {1}, 20, Rope::fromText("o\n")), "a short piece");
    const TextPiece wanted = arriving.next();
    check(wanted.isByLine && wanted.line == LineIndex{3}, "the line someone's looking at");
    check(!arriving.next().isNeeded, "nothing else until that's here");
    check(arriving.take(wanted, {14}, {3}, 20, Rope::fromText("four\n")), "the line");
    check(arriving.text().arrivedLine({3}).range == ByteRange{.start = {14}, .end = {18}},
          "it's here, and starts here");
    check(!arriving.text().arrivedLine({2}).isCut || arriving.text().arrivedLine({2}).isStarted,
          "and the one before isn't");
}

void testPiecesThatCannotBeRightAreRefused() {
    const auto take = [](ByteOffset start, LineIndex line, std::int64_t size, const char* piece) {
        ArrivingText arriving(20, 5, Rope::fromText("one\ntw"));
        return arriving.take(arriving.next(), start, line, size, Rope::fromText(piece));
    };
    check(take({6}, {1}, 20, "o\nthree\nfour\nx"), "a right one");
    check(!take({6}, {1}, 20, "o\n1\n2\n3\n4\n5\n"), "too many lines");
    check(!take({6}, {0}, 20, "o\n"), "a line that's before the one before it");
    check(!take({6}, {9}, 20, "o\n"), "a line that isn't in it");
    check(!take({6}, {1}, 21, "o\n"), "another size");
    check(!take({19}, {4}, 20, "too long"), "past the end");
    check(!take({-1}, {0}, 20, "x"), "before the start");
    check(!take({6}, {1}, 20, ""), "an empty one");
}

void testATextOfUnknownSize() {
    ArrivingText arriving;
    const TextPiece first = arriving.next();
    check(first.isNeeded && !first.isByLine && first.start == ByteOffset{0} && !arriving.next().isNeeded,
          "it starts at the start");
    check(arriving.take(first, {0}, {0}, 8, Rope::fromText("a\nb")) && !arriving.isWhole(), "then its size is known");
    const TextPiece next = arriving.next();
    check(next.start == ByteOffset{3} && arriving.take(next, {3}, {1}, 8, Rope::fromText("\nc\nd\n")),
          "and the rest comes");
    check(arriving.isWhole() && arriving.text().string() == "a\nb\nc\nd\n" && arriving.text().lineCount() == 5,
          "all of it");
    ArrivingText empty;
    check(empty.take(empty.next(), {0}, {0}, 0, {}) && empty.isWhole(), "one with nothing in it");
}

} // namespace

void transom::checks::testArriving() {
    testPiecesInAnyOrder();
    testWhatIsMissingSaysSo();
    testPiecesThatCannotBeRightAreRefused();
    testATextOfUnknownSize();
}
