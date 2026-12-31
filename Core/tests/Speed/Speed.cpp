#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"
#include "TransomCore/Language.h"
#include "TransomCore/MarkdownPreview.h"

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <functional>
#include <iterator>
#include <string>
#include <vector>

using namespace transom;

namespace {

double milliseconds(const std::function<void()>& work) {
    const auto start = std::chrono::steady_clock::now();
    work();
    return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
}

void print(const char* what, std::vector<double> times) {
    std::ranges::sort(times);
    std::printf("  %-28s median %7.2f ms, worst %7.2f ms\n", what, times[times.size() / 2], times.back());
}

} // namespace

// Times the core's part of what §6 of the plan limits, for each file: opening it, typing in it, and
// scrolling through it. Usage: Speed file…
int main(int count, char** values) {
    for (const std::string& path : std::vector<std::string>(values + 1, values + count)) {
        std::ifstream file(path, std::ios::binary);
        const std::string text{std::istreambuf_iterator<char>(file), {}};
        Document* document = Document::create();
        DocumentView* view = DocumentView::create(document);
        int jobs = 0;
        const auto finish = [&] {
            view->layoutViewport(view->anchoredTopRow(), 60, 0, 1200);
            while (document->needsParseJob()) {
                ParseJob* job = document->startParseJob();
                job->run();
                document->finishParseJob(job);
                transomReleaseParseJob(job);
                view->layoutViewport(view->anchoredTopRow(), 60, 0, 1200);
                ++jobs;
            }
        };
        std::printf("%s, %zu KB\n", path.c_str(), text.size() / 1024);
        const auto open = [&] {
            document->setText(text);
            document->readFormat();
            document->highlight(Language::ofFile(path.substr(path.rfind('/') + 1), document->firstLine()));
            finish();
        };
        if (path.ends_with(".md")) {
            const Rope whole = Rope::fromText(text);
            const auto preview = [&] { transomReleaseMarkdownPreview(MarkdownPreview::read(whole)); };
            print("preview, the first time", {milliseconds(preview)});
            MarkdownPreview* const earlier = MarkdownPreview::read(whole);
            print("preview, again",
                  {milliseconds([&] { transomReleaseMarkdownPreview(MarkdownPreview::readAfter(earlier, whole)); })});
            transomReleaseMarkdownPreview(earlier);
        }
        print("open, the first time", {milliseconds(open)});
        print("open", {milliseconds(open)});

        std::string before;
        for (std::int64_t line = 0; line < document->lines(); ++line) {
            before += line % 50 == 0 ? "changed" : "";
            before += document->text().string({.start = document->startOf({line}), .end = document->endOf({line})});
            before += '\n';
        }
        document->compareWith(Rope::fromText(before));
        print("comparing", {milliseconds([&] {
                  while (document->needsCompareJob()) {
                      CompareJob* job = document->startCompareJob();
                      job->run();
                      document->finishCompareJob(job);
                      transomReleaseCompareJob(job);
                  }
              })});

        jobs = 0;
        std::vector<double> keys;
        const std::string typed = "$name = strlen(\"x\"); /* a */ <b> ";
        for (int place = 1; place < 10; ++place) {
            const LineIndex line{document->lines() * place / 10};
            const ByteOffset offset = document->endOf(line);
            view->scrollTo(line, 0);
            finish();
            view->setSelection(offset, offset);
            for (const char character : typed) {
                keys.push_back(milliseconds([&] {
                    view->typeText(std::string(1, character));
                    static_cast<void>(view->bracketsAtCursor());
                    view->layoutViewport(view->anchoredTopRow(), 60, 0, 1200);
                }));
                finish();
            }
        }
        print("a key", keys);

        const auto timed = [&](const char* what, const std::function<void()>& command) {
            std::vector<double> times;
            for (int place = 1; place < 40; ++place) {
                const LineIndex line{document->lines() * place / 40};
                view->scrollTo(line, 0);
                view->setSelection(document->visibleEnd(line), document->visibleEnd(line));
                finish();
                times.push_back(milliseconds([&] {
                    command();
                    static_cast<void>(view->bracketsAtCursor());
                    view->layoutViewport(view->anchoredTopRow(), 60, 0, 1200);
                }));
                finish();
            }
            print(what, times);
        };
        timed("a new line", [&] { view->insertNewline(); });
        timed("a closing brace", [&] {
            view->insertNewline();
            view->typeText("}");
        });
        timed("delete", [&] { view->removeBackward(); });
        timed("moving a line", [&] { view->moveLines(true); });
        timed("commenting a line", [&] { view->toggleLineComment(); });
        timed("the next occurrence", [&] {
            view->addNextOccurrence();
            view->addNextOccurrence();
        });
        std::printf("  %-28s %d of %zu\n", "keys that needed a job", jobs, keys.size());

        const LineIndex middle{document->lines() / 2};
        view->scrollTo(middle, 0);
        view->setSelection(document->startOf(middle), document->startOf(middle));
        for (int cursor = 1; cursor < 20; ++cursor) {
            view->addCursorOnNextRow(false);
        }
        std::vector<double> together;
        for (const char character : typed) {
            finish();
            together.push_back(milliseconds([&] {
                view->typeText(std::string(1, character));
                view->layoutViewport(view->anchoredTopRow(), 60, 0, 1200);
            }));
        }
        print("a key at 20 cursors", together);

        std::vector<double> scrolls;
        for (std::int64_t top = 0; top < std::min<std::int64_t>(view->rowCount(), 20000); top += 23) {
            scrolls.push_back(milliseconds([&] { view->layoutViewport(static_cast<double>(top), 60, 0, 1200); }));
        }
        print("a frame of scrolling", scrolls);

        const auto search = [&](const char* what, const SearchQuery& query) {
            view->search(query);
            const double time = milliseconds([&] {
                while (view->needsSearchJob()) {
                    SearchJob* job = view->startSearchJob();
                    job->run();
                    view->finishSearchJob(job);
                    transomReleaseSearchJob(job);
                }
            });
            std::printf("  %-28s %lld matches in %.1f ms\n", what, static_cast<long long>(view->matchCount()), time);
        };
        search("finding a regex", {.text = R"(\w+\(.*\)$)", .isRegex = true});
        search("finding text", {.text = "in"});
        print("replacing all of it", {milliseconds([&] { view->replaceMatches("within"); })});
        print("undoing that", {milliseconds([&] { view->undo(); })});
        search("finding it again", {.text = "in"});

        // Everything on at once.
        LayoutMetrics metrics;
        print("wrapping every line", {milliseconds([&] {
                  metrics.wrapWidth = 600;
                  view->setLayoutMetrics(metrics);
                  view->layoutViewport(view->anchoredTopRow(), 60, 0, 1200);
              })});
        timed("a new line, wrapped", [&] { view->insertNewline(); });
        timed("a key, wrapped", [&] { view->typeText("n"); });
        print("folding everything", {milliseconds([&] {
                  view->foldAll();
                  view->layoutViewport(view->anchoredTopRow(), 60, 0, 1200);
              })});
        timed("a key, folded", [&] { view->typeText("n"); });
        timed("a new line, folded", [&] { view->insertNewline(); });
        std::vector<double> folded;
        for (std::int64_t top = 0; top < std::min<std::int64_t>(view->rowCount(), 20000); top += 23) {
            folded.push_back(milliseconds([&] { view->layoutViewport(static_cast<double>(top), 60, 0, 1200); }));
        }
        print("scrolling, folded", folded);
        view->unfoldAll();
        std::vector<double> wrapped;
        for (std::int64_t top = 0; top < std::min<std::int64_t>(view->rowCount(), 20000); top += 23) {
            wrapped.push_back(milliseconds([&] { view->layoutViewport(static_cast<double>(top), 60, 0, 1200); }));
        }
        print("scrolling, wrapped", wrapped);
        transomReleaseDocumentView(view);
        transomReleaseDocument(document);
    }
}
