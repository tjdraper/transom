#pragma once

#include "HtmlTags.h"
#include "TransomCore/MarkdownPreview.h"
#include "Tree.h"
#include "WrittenBlocks.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace transom::markdown {

// The tags that GitHub keeps. Any other shows what's inside it, or is shown as text.
enum class Tag : std::uint8_t {
    Root,
    Text,
    Link,
    Quote,
    Break,
    Caption,
    Code,
    Description,
    Descriptions,
    Details,
    Group,
    Heading,
    Rule,
    Image,
    Item,
    NumberedList,
    Paragraph,
    Picture,
    Preformatted,
    Inline,
    Source,
    Summary,
    Table,
    TableRow,
    TableSection,
    TableCell,
    Term,
    List,
    // These have no tag, and only come from Markdown.
    Alert,
    FrontMatter,
    Footnotes,
    Footnote,
    // Only for editing, around what's edited as its code, which is the first thing in it.
    Written,
    WrittenCode,
};

// Whether it's a block, and not part of a line of text.
bool isBlock(Tag tag);

enum class Origin : std::uint8_t { Markdown, HtmlInText, HtmlBlock };

struct Element {
    Tag tag = Tag::Root;
    Origin origin = Origin::Markdown;
    std::int32_t parent = -1;
    std::int32_t firstChild = -1;
    std::int32_t lastChild = -1;
    std::int32_t next = -1;
    ByteRange source;
    // `PreviewStyle`s that it gives its text.
    std::uint16_t styles = 0;
    int level = 0;
    bool isHeader = false;
    HtmlTag html;
    std::string text;
    bool isVerbatim = true;
    TaskState task = TaskState::None;
    ByteRange taskSource;
    // Of what's written, with how many there are as the level.
    PreviewHidden hidden = PreviewHidden::None;
    bool isChosen = false;
};

// Everything a Markdown file says, its HTML included, as the elements that a browser would make of it.
std::vector<Element> elementsOf(const Tree& tree);
// The same for editing `text`, with an element around each of `written`.
std::vector<Element> elementsOf(const Tree& tree, std::string_view text, const std::vector<WrittenBlock>& written);

} // namespace transom::markdown
