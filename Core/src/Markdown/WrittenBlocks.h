#pragma once

#include "TransomCore/MarkdownPreview.h"
#include "Tree.h"

#include <optional>
#include <string_view>
#include <vector>

namespace transom::markdown {

// A part of a file that's edited as its code: a whole block of HTML with the Markdown inside it, something that
// doesn't show at all, or a block that was chosen.
struct WrittenBlock {
    // Whole lines, without what each starts with in a quote or an item.
    ByteRange source;
    NodeId container = kNoNode;
    // The blocks in the container that it's made of. None for what only the tree's `outOfSight` have.
    NodeId first = kNoNode;
    NodeId last = kNoNode;
    PreviewHidden hidden = PreviewHidden::None;
    int hiddenCount = 0;
    // Where something in it ends that goes on no further, such as a comment. Not of HTML with a tag that has no end
    // yet, or of a link's address, which another can come right below.
    std::vector<ByteOffset> ends;
    bool isChosen = false;
};

// All of them, in the order they're written in. `chosen` is a place in the block that was chosen.
std::vector<WrittenBlock> writtenBlocks(std::string_view text, const Tree& tree, std::optional<ByteOffset> chosen = {});

// Whether a place is inside one, and not at its edge.
bool isInWritten(std::string_view text, ByteOffset place);

MappedText codeOf(std::string_view text, const Tree& tree, const WrittenBlock& block);

} // namespace transom::markdown
