#include "TransomCore/MarkdownPreview.h"

#include "Elements.h"
#include "Letters.h"
#include "PreviewBuilder.h"
#include "Tree.h"

namespace transom {

MarkdownPreview* MarkdownPreview::read(const Rope& text) {
    return readAfter(nullptr, text);
}

MarkdownPreview* MarkdownPreview::readAfter(const MarkdownPreview* earlier, const Rope& text) {
    return PreviewBuilder::make(markdown::elementsOf(markdown::readMarkdown(text.string())), earlier);
}

MarkdownPreview* MarkdownPreview::readForEditing(const MarkdownPreview* earlier, const Rope& text) {
    const std::string file = text.string();
    return PreviewBuilder::makeForEditing(markdown::elementsOf(markdown::readMarkdown(file)), earlier, file);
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
