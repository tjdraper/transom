#pragma once

#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"
#include "TransomCore/Language.h"

#include <cstddef>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace transom::checks {

// A text with a view of it, and what an app does between two frames.
struct OpenedText {
    struct Release {
        void operator()(Document* document) const { transomReleaseDocument(document); }
        void operator()(DocumentView* view) const { transomReleaseDocumentView(view); }
        void operator()(SearchJob* job) const { transomReleaseSearchJob(job); }
    };
    std::unique_ptr<Document, Release> document{Document::create()};
    std::unique_ptr<DocumentView, Release> view{DocumentView::create(document.get())};

    explicit OpenedText(std::string text, const std::string& language = "") {
        document->setText(std::move(text));
        document->readFormat();
        document->highlight(Language::withId(language));
        layOut();
    }

    void layOut() const {
        view->layoutViewport(view->anchoredTopRow(), 50, 0, 1000);
        while (document->needsParseJob()) {
            ParseJob* job = document->startParseJob();
            job->run();
            document->finishParseJob(job);
            transomReleaseParseJob(job);
            view->layoutViewport(view->anchoredTopRow(), 50, 0, 1000);
        }
    }

    void find() const {
        while (view->needsSearchJob()) {
            const std::unique_ptr<SearchJob, Release> job(view->startSearchJob());
            job->run();
            view->finishSearchJob(job.get());
        }
    }

    void find(const SearchQuery& query) const {
        view->search(query);
        find();
    }

    [[nodiscard]] std::string textIn(ByteRange range) const { return document->text().string(range); }

    [[nodiscard]] std::vector<ByteRange> matches() const {
        std::vector<ByteRange> found;
        found.reserve(static_cast<std::size_t>(view->matchCount()));
        for (std::int64_t index = 0; index < view->matchCount(); ++index) {
            found.push_back(view->match(index));
        }
        return found;
    }

    // Each match, between bars.
    [[nodiscard]] std::string matched() const {
        std::string all = "|";
        for (const ByteRange& match : matches()) {
            all += textIn(match) + "|";
        }
        return all;
    }

    [[nodiscard]] std::string selected() const {
        const SelectionSpan span = view->primarySelection();
        return textIn({.start = std::min(span.anchor, span.head), .end = std::max(span.anchor, span.head)});
    }

    // The place of a piece of the text, counting from its first.
    [[nodiscard]] ByteOffset place(std::string_view piece) const {
        return {static_cast<std::int64_t>(document->string().find(piece))};
    }

    void putCursor(ByteOffset offset) const { view->setSelection(offset, offset); }

    // The lines that show, by number, from what's laid out.
    [[nodiscard]] std::string shown() const {
        layOut();
        std::string lines;
        for (std::int32_t index = 0; index < view->fragmentCount(); ++index) {
            if (view->fragment(index).startsLine) {
                lines += (lines.empty() ? "" : " ") + std::to_string(view->fragment(index).line.value + 1);
            }
        }
        return lines;
    }
};

} // namespace transom::checks
