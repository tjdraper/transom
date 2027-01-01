#include "TransomCore/MarkdownPreview.h"

#include "Elements.h"
#include "Letters.h"
#include "PreviewBuilder.h"
#include "Tree.h"
#include "TypingPlace.h"
#include "WrittenBlocks.h"

#include <optional>
#include <string>
#include <vector>

namespace transom {

MarkdownPreview* MarkdownPreview::read(const Rope& text) {
    return readAfter(nullptr, text);
}

MarkdownPreview* MarkdownPreview::readAfter(const MarkdownPreview* earlier, const Rope& text) {
    return PreviewBuilder::make(markdown::elementsOf(markdown::readMarkdown(text.string())), earlier);
}

MarkdownPreview* MarkdownPreview::readForEditing(const MarkdownPreview* earlier, const Rope& text, ByteOffset cursor,
                                                 bool isBlockAsCode) {
    const std::string file = text.string();
    auto place = markdown::TypingPlace::of(file, cursor);
    // Code shows an empty line as it is, and something typed there could end the HTML around it.
    if (place && !isBlockAsCode && markdown::isInWritten(file, cursor)) {
        place.reset();
    }
    const std::string& read = place ? place->text() : file;
    markdown::Tree tree = markdown::readMarkdown(read, markdown::Extensions::forEditing());
    tree.putFootnotesBack();
    const auto chosen = isBlockAsCode ? std::optional(cursor) : std::nullopt;
    const std::vector<markdown::WrittenBlock> written = markdown::writtenBlocks(read, tree, chosen);
    return PreviewBuilder::makeForEditing(markdown::elementsOf(tree, read, written), earlier, read,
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
