#include "HtmlTags.h"

#include "Letters.h"

#include <algorithm>
#include <array>
#include <iterator>
#include <utility>

namespace transom::markdown {

namespace {

constexpr std::size_t kNone = std::string_view::npos;

std::size_t skipSpaces(std::string_view text, std::size_t offset) {
    while (offset < text.size() && isSpace(text[offset])) {
        ++offset;
    }
    return offset;
}

std::size_t nameEnd(std::string_view text, std::size_t offset) {
    if (offset >= text.size() || !isLetter(text[offset])) {
        return offset;
    }
    while (offset < text.size() && (isLetterOrDigit(text[offset]) || text[offset] == '-')) {
        ++offset;
    }
    return offset;
}

struct Attribute {
    std::string_view name;
    std::string_view value;
    std::size_t end = 0;
};

// After the spaces in front of it.
std::optional<Attribute> attributeAt(std::string_view text, std::size_t offset) {
    const auto startsName = [](char character) { return isLetter(character) || character == '_' || character == ':'; };
    if (offset >= text.size() || !startsName(text[offset])) {
        return std::nullopt;
    }
    std::size_t end = offset;
    while (end < text.size() && (startsName(text[end]) || isDigit(text[end]) || text[end] == '.' || text[end] == '-')) {
        ++end;
    }
    Attribute found{.name = text.substr(offset, end - offset), .value = {}, .end = end};
    const std::size_t equals = skipSpaces(text, end);
    if (equals >= text.size() || text[equals] != '=') {
        return found;
    }
    const std::size_t value = skipSpaces(text, equals + 1);
    if (value >= text.size()) {
        return std::nullopt;
    }
    if (text[value] == '"' || text[value] == '\'') {
        const std::size_t close = text.find(text[value], value + 1);
        if (close == kNone) {
            return std::nullopt;
        }
        found.value = text.substr(value + 1, close - value - 1);
        found.end = close + 1;
        return found;
    }
    const std::size_t close = std::min(text.find_first_of(" \t\n\r\f\v\"'=<>`", value), text.size());
    if (close == value) {
        return std::nullopt;
    }
    found.value = text.substr(value, close - value);
    found.end = close;
    return found;
}

template <typename Take> std::size_t readOpeningTag(std::string_view text, const Take& take) {
    std::size_t offset = nameEnd(text, 1);
    if (text.empty() || text[0] != '<' || offset == 1) {
        return 0;
    }
    while (true) {
        const std::size_t next = skipSpaces(text, offset);
        const auto attribute = next > offset ? attributeAt(text, next) : std::nullopt;
        if (!attribute) {
            offset = next;
            break;
        }
        take(*attribute);
        offset = attribute->end;
    }
    if (offset < text.size() && text[offset] == '/') {
        ++offset;
    }
    return offset < text.size() && text[offset] == '>' ? offset + 1 : 0;
}

// The tags that start CommonMark's sixth kind of HTML block, in order.
constexpr std::array<std::string_view, 62> kBlockTags = {
    "address",  "article",    "aside",  "base",    "basefont", "blockquote", "body",     "caption",  "center",
    "col",      "colgroup",   "dd",     "details", "dialog",   "dir",        "div",      "dl",       "dt",
    "fieldset", "figcaption", "figure", "footer",  "form",     "frame",      "frameset", "h1",       "h2",
    "h3",       "h4",         "h5",     "h6",      "head",     "header",     "hr",       "html",     "iframe",
    "legend",   "li",         "link",   "main",    "menu",     "menuitem",   "nav",      "noframes", "ol",
    "optgroup", "option",     "p",      "param",   "search",   "section",    "summary",  "table",    "tbody",
    "td",       "tfoot",      "th",     "thead",   "title",    "tr",         "track",    "ul"};

constexpr std::array<std::string_view, 4> kVerbatimTags = {"pre", "script", "style", "textarea"};

bool startsVerbatimBlock(std::string_view line) {
    return std::ranges::any_of(kVerbatimTags, [&](std::string_view tag) {
        const std::string_view rest = line.substr(1);
        return startsWithIgnoringCase(rest, tag) &&
               (rest.size() == tag.size() || isSpace(rest[tag.size()]) || rest[tag.size()] == '>');
    });
}

bool startsWithBlockTag(std::string_view line) {
    const std::size_t start = line.size() > 1 && line[1] == '/' ? 2 : 1;
    const std::size_t end = nameEnd(line, start);
    const std::string_view after = line.substr(end);
    return std::ranges::binary_search(kBlockTags, std::string_view(lowered(line.substr(start, end - start)))) &&
           (after.empty() || isSpace(after[0]) || after[0] == '>' || after.starts_with("/>"));
}

} // namespace

const std::string* HtmlTag::attribute(std::string_view name) const {
    const auto found = std::ranges::find(attributes, name, &std::pair<std::string, std::string>::first);
    return found == attributes.end() ? nullptr : &found->second;
}

std::size_t openingTagLength(std::string_view text) {
    return readOpeningTag(text, [](const Attribute&) {});
}

std::size_t closingTagLength(std::string_view text) {
    if (!text.starts_with("</")) {
        return 0;
    }
    const std::size_t name = nameEnd(text, 2);
    const std::size_t end = skipSpaces(text, name);
    return name > 2 && end < text.size() && text[end] == '>' ? end + 1 : 0;
}

std::size_t HtmlScanner::through(std::string_view end, std::size_t from, std::size_t offset, std::size_t& none) {
    if (offset >= none) {
        return 0;
    }
    const std::size_t found = text_.find(end, from);
    if (found == kNone) {
        none = offset;
        return 0;
    }
    return found + end.size() - offset;
}

std::size_t HtmlScanner::lengthAt(std::size_t offset) {
    const std::string_view rest = text_.substr(offset);
    if (rest.starts_with("<!-->")) {
        return 5;
    }
    if (rest.starts_with("<!--->")) {
        return 6;
    }
    if (rest.starts_with("<!--")) {
        return through("-->", offset + 4, offset, noComment_);
    }
    if (rest.starts_with("<?")) {
        return through("?>", offset + 2, offset, noInstruction_);
    }
    if (rest.starts_with("<![CDATA[")) {
        return through("]]>", offset + 9, offset, noData_);
    }
    if (rest.starts_with("<!") && rest.size() > 2 && isLetter(rest[2])) {
        return through(">", offset + 2, offset, noDeclaration_);
    }
    return rest.starts_with("</") ? closingTagLength(rest) : openingTagLength(rest);
}

std::optional<HtmlTag> readTag(std::string_view text) {
    HtmlTag tag;
    if (text.starts_with("</")) {
        tag.isClosing = true;
        tag.name = lowered(text.substr(2, nameEnd(text, 2) - 2));
        return tag;
    }
    tag.name = lowered(text.substr(1, nameEnd(text, 1) - 1));
    if (tag.name.empty()) {
        return std::nullopt;
    }
    readOpeningTag(text, [&](const Attribute& attribute) {
        std::string name = lowered(attribute.name);
        // The first of two with one name counts.
        if (tag.attribute(name) == nullptr) {
            tag.attributes.emplace_back(std::move(name), unescapedEntities(attribute.value));
        }
    });
    return tag;
}

int htmlBlockKind(std::string_view line, bool isInParagraph) {
    if (line.empty() || line[0] != '<') {
        return 0;
    }
    if (startsVerbatimBlock(line)) {
        return 1;
    }
    if (line.starts_with("<!--")) {
        return 2;
    }
    if (line.starts_with("<?")) {
        return 3;
    }
    if (line.starts_with("<![CDATA[")) {
        return 5;
    }
    if (line.starts_with("<!") && line.size() > 2 && isLetter(line[2])) {
        return 4;
    }
    if (startsWithBlockTag(line)) {
        return 6;
    }
    const std::size_t length = line.starts_with("</") ? closingTagLength(line) : openingTagLength(line);
    return !isInParagraph && length > 0 && isBlank(line.substr(length)) ? 7 : 0;
}

bool endsHtmlBlock(std::string_view line, int kind) {
    switch (kind) {
    case 1: {
        const std::string text = lowered(line);
        return std::ranges::any_of(kVerbatimTags, [&](std::string_view tag) {
            return text.find("</" + std::string(tag) + ">") != std::string::npos;
        });
    }
    case 2:
        return line.find("-->") != kNone;
    case 3:
        return line.find("?>") != kNone;
    case 4:
        return line.find('>') != kNone;
    case 5:
        return line.find("]]>") != kNone;
    default:
        return false;
    }
}

} // namespace transom::markdown
