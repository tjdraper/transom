#pragma once

#include <cstdint>

namespace transom {

// What a piece of text is, for a theme to color. A query in `Languages/` names one by its name here, in
// lowercase.
enum class StyleId : std::uint8_t {
    Plain,
    Keyword,
    String,
    // Inside a string: `\n`, and the operators of a regular expression.
    Escape,
    Comment,
    Number,
    Constant,
    Type,
    Function,
    Variable,
    Parameter,
    Property,
    Operator,
    Punctuation,
    Tag,
    Attribute,
    Namespace,
    // `@Override`, `#[Route]`, and `#include`: what's said about code and isn't run.
    Annotation,
    Heading,
    Link,
    Emphasis,
    Strong,
    // Code quoted in prose.
    Code,
};

struct StyleSpan {
    std::int32_t start = 0;
    std::int32_t length = 0;
    StyleId style = StyleId::Plain;
    friend bool operator==(const StyleSpan&, const StyleSpan&) = default;
};

} // namespace transom
