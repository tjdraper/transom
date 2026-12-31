#include "Links.h"

#include "Letters.h"

#include <algorithm>
#include <array>

namespace transom::markdown {

namespace {

// CommonMark has a limit for labels only. These keep a text made to do harm from being read over and over.
constexpr std::size_t kLongestLabel = 1000;
constexpr std::size_t kLongestPart = 20000;
constexpr int kMostParentheses = 32;

std::size_t skipSpaces(std::string_view text, std::size_t offset) {
    while (offset < text.size() && isSpace(text[offset])) {
        ++offset;
    }
    return offset;
}

bool isEscape(std::string_view text, std::size_t offset) {
    return text[offset] == '\\' && offset + 1 < text.size() && isAsciiPunctuation(text[offset + 1]);
}

std::optional<LinkPart> bracketedAddress(std::string_view text) {
    for (std::size_t offset = 1; offset < std::min(text.size(), kLongestPart); ++offset) {
        if (isEscape(text, offset)) {
            ++offset;
        } else if (text[offset] == '\n' || text[offset] == '<') {
            return std::nullopt;
        } else if (text[offset] == '>') {
            return LinkPart{.text = unescaped(text.substr(1, offset - 1)), .length = offset + 1};
        }
    }
    return std::nullopt;
}

// The part of an address after its first characters that belongs to it, by GitHub's rules for its end.
std::size_t trimmedAddressEnd(std::string_view text, std::size_t end) {
    const auto stop = std::min(text.find('<'), end);
    end = stop;
    auto opened = std::ranges::count(text.substr(0, end), '(');
    auto closed = std::ranges::count(text.substr(0, end), ')');
    while (end > 0) {
        const char last = text[end - 1];
        if (std::string_view("?!.,:*_~'\"").find(last) != std::string_view::npos) {
            --end;
        } else if (last == ';') {
            std::size_t start = end - 1;
            while (start > 0 && isLetterOrDigit(text[start - 1])) {
                --start;
            }
            end = start > 0 && start < end - 1 && text[start - 1] == '&' ? start - 1 : end - 1;
        } else if (last == ')' && closed > opened) {
            --closed;
            --end;
        } else {
            break;
        }
    }
    return end;
}

std::size_t domainLength(std::string_view text, bool canBeShort) {
    std::size_t dots = 0;
    bool hasUnderscoreBefore = false;
    bool hasUnderscore = false;
    std::size_t offset = 0;
    for (; offset < text.size(); ++offset) {
        const char character = text[offset];
        if (character == '_') {
            hasUnderscore = true;
        } else if (character == '.') {
            hasUnderscoreBefore = hasUnderscore;
            hasUnderscore = false;
            ++dots;
        } else if (!isLetterOrDigit(character) && character != '-' && static_cast<unsigned char>(character) < 0x80) {
            break;
        }
    }
    if (hasUnderscoreBefore || hasUnderscore) {
        return 0;
    }
    return canBeShort || dots > 0 ? offset : 0;
}

std::size_t addressEnd(std::string_view text, std::size_t from) {
    while (from < text.size() && !isSpace(text[from]) && text[from] != '<') {
        ++from;
    }
    return trimmedAddressEnd(text, from);
}

} // namespace

std::size_t linkLabelLength(std::string_view text) {
    if (text.empty() || text[0] != '[') {
        return 0;
    }
    for (std::size_t offset = 1; offset < std::min(text.size(), kLongestLabel + 2); ++offset) {
        if (text[offset] == '\\') {
            ++offset;
        } else if (text[offset] == '[') {
            return 0;
        } else if (text[offset] == ']') {
            return offset + 1;
        }
    }
    return 0;
}

std::optional<LinkPart> linkAddress(std::string_view text) {
    if (!text.empty() && text[0] == '<') {
        return bracketedAddress(text);
    }
    int depth = 0;
    std::size_t offset = 0;
    for (; offset < std::min(text.size(), kLongestPart); ++offset) {
        const char character = text[offset];
        if (isEscape(text, offset)) {
            ++offset;
        } else if (character == '(') {
            if (++depth > kMostParentheses) {
                return std::nullopt;
            }
        } else if (character == ')') {
            if (depth == 0) {
                break;
            }
            --depth;
        } else if (isSpace(character)) {
            break;
        }
    }
    if (depth != 0 || (offset == 0 && (text.empty() || text[0] != ')'))) {
        return std::nullopt;
    }
    return LinkPart{.text = unescaped(text.substr(0, offset)), .length = offset};
}

std::optional<LinkPart> linkTitle(std::string_view text) {
    if (text.empty() || (text[0] != '"' && text[0] != '\'' && text[0] != '(')) {
        return std::nullopt;
    }
    const char close = text[0] == '(' ? ')' : text[0];
    for (std::size_t offset = 1; offset < std::min(text.size(), kLongestPart); ++offset) {
        if (text[offset] == '\\') {
            ++offset;
        } else if (text[offset] == close) {
            return LinkPart{.text = unescaped(text.substr(1, offset - 1)), .length = offset + 1};
        } else if (text[offset] == '(' && close == ')') {
            return std::nullopt;
        }
    }
    return std::nullopt;
}

std::optional<LinkEnd> linkEnd(std::string_view text) {
    if (text.empty() || text[0] != '(') {
        return std::nullopt;
    }
    std::size_t offset = skipSpaces(text, 1);
    const auto address = linkAddress(text.substr(offset));
    if (!address) {
        return std::nullopt;
    }
    LinkEnd end{.address = address->text, .title = {}, .length = 0};
    offset += address->length;
    const std::size_t next = skipSpaces(text, offset);
    if (next > offset) {
        if (const auto title = linkTitle(text.substr(next))) {
            end.title = title->text;
            offset = next + title->length;
        }
    }
    offset = skipSpaces(text, offset);
    if (offset >= text.size() || text[offset] != ')') {
        return std::nullopt;
    }
    end.length = offset + 1;
    return end;
}

std::optional<Definition> definitionAt(std::string_view text) {
    const std::size_t label = linkLabelLength(text);
    if (label == 0 || label >= text.size() || text[label] != ':') {
        return std::nullopt;
    }
    Definition found{.label = normalizedLabel(text.substr(1, label - 2)), .end = {}};
    std::size_t offset = skipSpaces(text, label + 1);
    const auto address = linkAddress(text.substr(offset));
    if (!address || found.label.empty()) {
        return std::nullopt;
    }
    found.end.address = address->text;
    offset += address->length;
    // Nothing but spaces can follow on the line.
    const auto lineEnd = [&](std::size_t from) -> std::size_t {
        while (from < text.size() && isSpaceOrTab(text[from])) {
            ++from;
        }
        if (from >= text.size()) {
            return text.size();
        }
        return text[from] == '\n' ? from + 1 : 0;
    };
    const std::size_t next = skipSpaces(text, offset);
    if (next > offset) {
        if (const auto title = linkTitle(text.substr(next))) {
            if (const std::size_t end = lineEnd(next + title->length); end > 0) {
                found.end.title = title->text;
                found.end.length = end;
                return found;
            }
        }
    }
    found.end.length = lineEnd(offset);
    return found.end.length > 0 ? std::optional(found) : std::nullopt;
}

std::size_t webAddressLength(std::string_view text) {
    constexpr std::array<std::string_view, 3> kSchemes = {"http://", "https://", "ftp://"};
    for (const std::string_view scheme : kSchemes) {
        if (!startsWithIgnoringCase(text, scheme)) {
            continue;
        }
        const std::string_view rest = text.substr(scheme.size());
        if (rest.empty() || (!isLetterOrDigit(rest[0]) && static_cast<unsigned char>(rest[0]) < 0x80)) {
            return 0;
        }
        const std::size_t domain = domainLength(rest, true);
        return domain == 0 ? 0 : addressEnd(text, scheme.size() + domain);
    }
    return 0;
}

std::size_t wwwAddressLength(std::string_view text) {
    if (!text.starts_with("www.")) {
        return 0;
    }
    const std::size_t domain = domainLength(text, false);
    return domain == 0 ? 0 : addressEnd(text, domain);
}

std::optional<EmailFound> emailAround(std::string_view text, std::size_t sign, std::size_t from) {
    const auto isInName = [](char character) {
        return isLetterOrDigit(character) || std::string_view(".+-_").find(character) != std::string_view::npos;
    };
    std::size_t start = sign;
    while (start > from && isInName(text[start - 1])) {
        --start;
    }
    if (start == sign) {
        return std::nullopt;
    }
    EmailFound found{.start = start, .end = 0, .hasScheme = false};
    constexpr std::string_view kChat = "xmpp:";
    bool isChat = false;
    for (const std::string_view scheme : {std::string_view("mailto:"), kChat}) {
        if (start >= from + scheme.size() && text.substr(start - scheme.size(), scheme.size()) == scheme &&
            (start == scheme.size() || !isLetterOrDigit(text[start - scheme.size() - 1]))) {
            found.start = start - scheme.size();
            found.hasScheme = true;
            isChat = scheme == kChat;
        }
    }
    std::size_t end = sign + 1;
    int dots = 0;
    while (end < text.size()) {
        const char character = text[end];
        if (character == '.' && end + 1 < text.size() && isLetterOrDigit(text[end + 1])) {
            ++dots;
        } else if (!isLetterOrDigit(character) && character != '-' && character != '_') {
            break;
        }
        ++end;
    }
    if (dots == 0 || !isLetter(text[end - 1])) {
        return std::nullopt;
    }
    if (isChat && end < text.size() && text[end] == '/') {
        while (end + 1 < text.size() && (isLetterOrDigit(text[end + 1]) ||
                                         (std::string_view("@.").find(text[end + 1]) != std::string_view::npos &&
                                          end + 2 < text.size() && isLetterOrDigit(text[end + 2])))) {
            ++end;
        }
        ++end;
    }
    found.end = end;
    return found;
}

} // namespace transom::markdown
