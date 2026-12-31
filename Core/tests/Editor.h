#pragma once

#include "Checks.h"
#include "TransomCore/Document.h"
#include "TransomCore/DocumentView.h"
#include "TransomCore/Language.h"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>
#include <source_location>
#include <string>
#include <string_view>
#include <vector>

namespace transom::checks {

// Texts are written with ¦ for a cursor, and « and » around a selection. ‹ and › are around one whose cursor is
// at its start.
struct Editor {
    struct Release {
        void operator()(Document* document) const { transomReleaseDocument(document); }
        void operator()(DocumentView* view) const { transomReleaseDocumentView(view); }
    };
    std::unique_ptr<Document, Release> document;
    std::unique_ptr<DocumentView, Release> view;

    Editor(const std::string& language, std::string_view marked) {
        std::string text;
        std::vector<ByteOffset> places;
        std::vector<bool> reversed;
        for (std::size_t index = 0; index < marked.size();) {
            const std::string_view rest = marked.substr(index);
            const ByteOffset here{static_cast<std::int64_t>(text.size())};
            if (rest.starts_with("¦")) {
                places.push_back(here);
                places.push_back(here);
                reversed.push_back(false);
                index += std::string_view("¦").size();
            } else if (rest.starts_with("«") || rest.starts_with("»")) {
                places.push_back(here);
                if (rest.starts_with("»")) {
                    reversed.push_back(false);
                }
                index += std::string_view("«").size();
            } else if (rest.starts_with("‹") || rest.starts_with("›")) {
                places.push_back(here);
                if (rest.starts_with("›")) {
                    reversed.push_back(true);
                }
                index += std::string_view("‹").size();
            } else {
                text.push_back(marked[index]);
                ++index;
            }
        }
        document.reset(Document::create());
        view.reset(DocumentView::create(document.get()));
        document->setText(text);
        document->readFormat();
        document->setIndentation({});
        document->highlight(Language::withId(language));
        parse();
        view->selectSpans(spans(places, reversed));
    }

    static std::vector<SelectionSpan> spans(const std::vector<ByteOffset>& places, const std::vector<bool>& reversed) {
        std::vector<SelectionSpan> found;
        for (std::size_t index = 0; index < reversed.size(); ++index) {
            const ByteOffset start = places[index * 2];
            const ByteOffset end = places[(index * 2) + 1];
            found.push_back(reversed[index] ? SelectionSpan{.anchor = end, .head = start}
                                            : SelectionSpan{.anchor = start, .head = end});
        }
        return found;
    }

    void parse() const {
        view->layoutViewport(0, 50, 0, 1000);
        while (document->needsParseJob()) {
            ParseJob* job = document->startParseJob();
            job->run();
            document->finishParseJob(job);
            transomReleaseParseJob(job);
            view->layoutViewport(0, 50, 0, 1000);
        }
    }

    // As someone types it, with each key shown before the next.
    void type(std::string_view text) const {
        for (const char character : text) {
            if (character == '\n') {
                view->insertNewline();
            } else if (character == '\b') {
                view->removeBackward();
            } else {
                view->typeText(std::string(1, character));
            }
            parse();
        }
    }

    [[nodiscard]] std::string marked() const {
        std::string text = document->string();
        for (std::int32_t index = view->selectionCount(); index-- > 0;) {
            const SelectionSpan span = view->selection(index);
            const auto start = static_cast<std::size_t>(std::min(span.anchor, span.head).value);
            const auto end = static_cast<std::size_t>(std::max(span.anchor, span.head).value);
            if (start == end) {
                text.insert(start, "¦");
            } else {
                const bool isReversed = span.head < span.anchor;
                text.insert(end, isReversed ? "›" : "»");
                text.insert(start, isReversed ? "‹" : "«");
            }
        }
        return text;
    }
};

inline void expect(const std::string& language, std::string_view before, const std::function<void(const Editor&)>& act,
                   std::string_view after, const std::source_location& where = std::source_location::current()) {
    const Editor editor(language, before);
    const std::string original = editor.document->string();
    act(editor);
    const std::string found = editor.marked();
    check(found == after, "expected:\n" + std::string(after) + "\nfound:\n" + found, where);
    const std::string edited = editor.document->string();
    while (editor.document->canUndo()) {
        editor.view->undo();
    }
    check(editor.document->string() == original, "undone", where);
    while (editor.document->canRedo()) {
        editor.view->redo();
    }
    check(editor.document->string() == edited, "redone", where);
}

} // namespace transom::checks
