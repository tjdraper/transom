#pragma once

#include <cstddef>
#include <optional>
#include <string>
#include <string_view>

namespace transom::markdown {

// The length of a label with its brackets, at the start of a text, or 0.
std::size_t linkLabelLength(std::string_view text);

struct LinkPart {
    std::string text;
    std::size_t length = 0;
};
std::optional<LinkPart> linkAddress(std::string_view text);
std::optional<LinkPart> linkTitle(std::string_view text);

// What follows a link's text: `(address "title")`.
struct LinkEnd {
    std::string address;
    std::string title;
    std::size_t length = 0;
};
std::optional<LinkEnd> linkEnd(std::string_view text);

// A line such as `[label]: address "title"`, which can take up more than one.
struct Definition {
    std::string label;
    LinkEnd end;
};
std::optional<Definition> definitionAt(std::string_view text);

// The length of an address that's a link without anything around it, at the start of a text, or 0.
std::size_t webAddressLength(std::string_view text);
// The same for one that starts with `www.`, which has no scheme.
std::size_t wwwAddressLength(std::string_view text);
// An email address around an `@`, with where it starts, when there is one.
struct EmailFound {
    std::size_t start = 0;
    std::size_t end = 0;
    bool hasScheme = false;
};
std::optional<EmailFound> emailAround(std::string_view text, std::size_t sign, std::size_t from);

} // namespace transom::markdown
