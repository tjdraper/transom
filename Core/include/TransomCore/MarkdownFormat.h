#pragma once

#include <cstdint>

namespace transom {

// What the Format menu's commands make of a Markdown file's text.
enum class MarkdownFormat : std::uint8_t {
    Bold,
    Italic,
    Strikethrough,
    Code,
    Link,
    Paragraph,
    Heading1,
    Heading2,
    Heading3,
    Heading4,
    Heading5,
    Heading6,
    NumberedList,
    BulletedList,
    TaskList,
    CheckTask,
    Quote,
    CodeBlock,
};

} // namespace transom
