#include "TransomCore/MarkdownPreview.h"

#include "Elements.h"
#include "Letters.h"
#include "PreviewBuilder.h"
#include "Tree.h"
#include "TypingPlace.h"

namespace transom {

MarkdownPreview* MarkdownPreview::read(const Rope& text) {
    return readAfter(nullptr, text);
}

MarkdownPreview* MarkdownPreview::readAfter(const MarkdownPreview* earlier, const Rope& text) {
    return PreviewBuilder::make(markdown::elementsOf(markdown::readMarkdown(text.string())), earlier);
}

MarkdownPreview* MarkdownPreview::readForEditing(const MarkdownPreview* earlier, const Rope& text, ByteOffset cursor) {
    const std::string file = text.string();
    const auto place = markdown::TypingPlace::of(file, cursor);
    const std::string& read = place ? place->text() : file;
    return PreviewBuilder::makeForEditing(markdown::elementsOf(markdown::readMarkdown(read)), earlier, read,
                                          place ? &*place : nullptr, cursor);
}

bool MarkdownPreview::isEmptyPlace(const Rope& text, ByteOffset cursor) {
    const LineIndex line = text.line(cursor);
    const ByteOffset start = text.lineStart(line);
    return markdown::TypingPlace::of(text.string({.start = start, .end = text.lineEnd(line)}), {cursor - start})
        .has_value();
}

bool MarkdownPreview::showsMark(ByteRange span, ByteOffset anchor, ByteOffset head) {
    const auto isIn = [&](ByteOffset place) { return span.start <= place && place <= span.end; };
    return isIn(anchor) || isIn(head);
}

std::int32_t MarkdownPreview::blockNamed(const std::string& name) const {
    // GitHub puts names in lowercase, and people write links to them either way.
    for (const std::string& written : {name, markdown::lowered(name)}) {
        const auto found = names_.find(written);
        if (found != names_.end()) {
            return found->second;
        }
    }
    return -1;
}

} // namespace transom

void transomRetainMarkdownPreview(transom::MarkdownPreview* preview) {
    preview->references_.fetch_add(1, std::memory_order_relaxed);
}

void transomReleaseMarkdownPreview(transom::MarkdownPreview* preview) {
    if (preview->references_.fetch_sub(1, std::memory_order_acq_rel) == 1) {
        delete preview;
    }
}
