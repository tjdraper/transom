#include "SearchPattern.h"

#include "TransomCore/Characters.h"

#include "re2/re2.h"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <utility>

namespace transom {

namespace {

using re2::RE2;
using re2::StringPiece;

// How much of a text is copied at once, since RE2 can't read a rope. A match that starts in one piece can be this
// much longer than the piece.
constexpr std::int64_t kPiece = std::int64_t{64} * 1024 * 1024;
constexpr std::int64_t kLongestPastPiece = std::int64_t{1024} * 1024;

RE2::Options optionsFor(bool matchesCase) {
    RE2::Options options;
    options.set_case_sensitive(matchesCase);
    options.set_log_errors(false);
    options.set_max_mem(std::int64_t{32} * 1024 * 1024);
    return options;
}

// Part of a text in one piece, with a bit of what's around it, so that `^` and `\b` see it.
class Piece {
public:
    Piece(const Rope& text, ByteRange range, bool isByLines) {
        constexpr std::int64_t kAround = 8;
        start_ = text.boundary(std::max(range.start - kAround, ByteOffset{0}));
        const ByteOffset end = std::min(range.end + kAround, text.endOffset());
        bytes_ = text.string({.start = start_, .end = end});
        if (isByLines && bytes_.find('\r') != std::string::npos) {
            std::size_t kept = 0;
            for (std::size_t index = 0; index < bytes_.size(); ++index) {
                if (bytes_[index] == '\r' && index + 1 < bytes_.size() && bytes_[index + 1] == '\n') {
                    returns_.push_back(static_cast<std::int64_t>(kept));
                } else {
                    bytes_[kept++] = bytes_[index];
                }
            }
            bytes_.resize(kept);
        }
    }

    [[nodiscard]] StringPiece bytes() const { return {bytes_.data(), bytes_.size()}; }

    // Before the `\r` of a line ending, for a place before its `\n`.
    [[nodiscard]] ByteOffset inText(std::size_t place) const {
        const auto position = static_cast<std::int64_t>(place);
        const auto before = std::ranges::lower_bound(returns_, position) - returns_.begin();
        return start_ + position + before;
    }

    [[nodiscard]] std::size_t inBytes(ByteOffset offset) const {
        const std::int64_t distance = offset - start_;
        // Each `\r` that was left out is at its own place plus those before it.
        std::int64_t before = 0;
        std::int64_t count = std::ssize(returns_);
        while (count > 0) {
            const std::int64_t half = count / 2;
            if (returns_[static_cast<std::size_t>(before + half)] + before + half < distance) {
                before += half + 1;
                count -= half + 1;
            } else {
                count = half;
            }
        }
        return static_cast<std::size_t>(distance - before);
    }

private:
    ByteOffset start_;
    std::string bytes_;
    // Where each `\r` that was left out would be, among the bytes that are here.
    std::vector<std::int64_t> returns_;
};

std::string_view viewOf(StringPiece piece) {
    return piece.data() == nullptr ? std::string_view() : std::string_view(piece.data(), piece.size());
}

bool isWord(char32_t character) {
    return classify(character) == CharacterClass::Word && character != 0;
}

bool isWholeWords(const Rope& text, ByteRange match) {
    const auto meets = [&](ByteOffset place) {
        return place > ByteOffset{0} && place < text.endOffset() && isWord(characterBefore(text, place).character) &&
               isWord(characterAt(text, place).character);
    };
    return !meets(match.start) && !meets(match.end);
}

// Calls `visit` with where each group's `(?` is, for one that has a name.
void eachNamedGroup(const std::string& source, const std::function<std::size_t(std::size_t)>& visit) {
    bool isInSet = false;
    for (std::size_t index = 0; index < source.size(); ++index) {
        const std::string_view rest = std::string_view(source).substr(index);
        if (rest[0] == '\\') {
            ++index;
        } else if (rest[0] == '[' || rest[0] == ']') {
            isInSet = rest[0] == '[';
        } else if (!isInSet && (rest.starts_with("(?<") || rest.starts_with("(?P<"))) {
            index = visit(index);
        }
    }
}

} // namespace

SearchPattern::SearchPattern(SearchQuery query) : query_(std::move(query)) {
    const bool namesReturn =
        query_.text.find('\r') != std::string::npos || (query_.isRegex && query_.text.find("\\r") != std::string::npos);
    isByLines_ = !namesReturn;
    const RE2::Options options = optionsFor(query_.matchesCase);
    std::string source = query_.text;
    if (query_.isRegex) {
        // The way most write a named group, which this version of RE2 doesn't know.
        eachNamedGroup(source, [&](std::size_t start) {
            if (source[start + 2] == '<' && source.size() > start + 3 && source[start + 3] != '=' &&
                source[start + 3] != '!') {
                source.insert(start + 2, 1, 'P');
            }
            return start + 2;
        });
        const RE2 own(source, options);
        if (!own.ok()) {
            regex_ = std::make_unique<RE2>(source, options);
            return;
        }
        groups_ = own.NumberOfCapturingGroups();
        names_ = own.NamedCapturingGroups();
        if (query_.isWholeWords && !names_.empty()) {
            // Two groups can't have the same name, and the pattern is written twice below.
            eachNamedGroup(source, [&](std::size_t start) {
                source.erase(start + 1, source.find('>', start) - start);
                return start;
            });
        }
    } else {
        source = RE2::QuoteMeta(source);
    }
    if (query_.isWholeWords) {
        // The first way finds a longer choice that ends with the word, as in "foo|foobar". The second is for a
        // match that starts or ends with something other than a letter.
        std::string both = "(\\b(?:";
        both += source;
        both += ")\\b)|(?:";
        both += source;
        both += ')';
        source = std::move(both);
    }
    regex_ = std::make_unique<RE2>("(?m)" + source, options);
}

SearchPattern::~SearchPattern() = default;

std::string SearchPattern::problem() const {
    return regex_->ok() ? std::string() : regex_->error();
}

bool SearchPattern::staysInLine() const {
    return !query_.isRegex && query_.text.find('\n') == std::string::npos;
}

void SearchPattern::eachMatch(const Rope& text, ByteRange within, const std::atomic<bool>* isStopped,
                              const std::function<bool(ByteRange)>& found) const {
    if (!regex_->ok() || query_.text.empty()) {
        return;
    }
    const auto isDone = [&] { return isStopped != nullptr && *isStopped; };
    for (ByteOffset from = within.start; from < within.end && !isDone();) {
        const ByteOffset end = std::min(from + kPiece, within.end);
        const Piece piece(text, {.start = from, .end = std::min(end + kLongestPastPiece, within.end)}, isByLines_);
        const std::size_t last = piece.inBytes(std::min(end + kLongestPastPiece, within.end));
        const std::size_t firstOfNext = piece.inBytes(end);
        std::size_t place = piece.inBytes(from);
        while (place < last && !isDone()) {
            StringPiece match;
            if (!regex_->Match(piece.bytes(), place, last, RE2::UNANCHORED, &match, 1)) {
                break;
            }
            const auto start = static_cast<std::size_t>(match.data() - piece.bytes().data());
            if (end < within.end && start >= firstOfNext) {
                break;
            }
            const ByteRange range{.start = piece.inText(start), .end = piece.inText(start + match.size())};
            const bool isKept = !match.empty() && (!query_.isWholeWords || isWholeWords(text, range));
            if (isKept && !found(range)) {
                return;
            }
            // An empty one, or part of a word, can be right before one that counts.
            place = isKept ? start + match.size() : start + 1;
            while (place < last && (static_cast<unsigned char>(piece.bytes()[place]) & 0xC0U) == 0x80U) {
                ++place;
            }
            from = piece.inText(place);
        }
        from = std::max(from, end);
    }
}

std::string SearchPattern::replacement(const Rope& text, ByteRange match, std::string_view with) const {
    if (!query_.isRegex || !regex_->ok()) {
        return std::string(with);
    }
    const Piece piece(text, match, isByLines_);
    std::vector<StringPiece> found(static_cast<std::size_t>(regex_->NumberOfCapturingGroups()) + 1);
    const bool isMatch = regex_->Match(piece.bytes(), piece.inBytes(match.start), piece.inBytes(match.end),
                                       RE2::ANCHOR_BOTH, found.data(), static_cast<int>(found.size()));
    std::vector<std::string_view> groups(static_cast<std::size_t>(groups_) + 1);
    groups[0] = isMatch ? viewOf(found[0]) : std::string_view();
    // For whole words, the query is in the pattern twice, and only one of the two matched.
    std::size_t first = 1;
    if (query_.isWholeWords) {
        first = found[1].data() == nullptr ? 2 + static_cast<std::size_t>(groups_) : 2;
    }
    for (std::size_t group = 1; isMatch && group < groups.size(); ++group) {
        groups[group] = viewOf(found[first + group - 1]);
    }
    return expanded(groups, with);
}

namespace {

// Changes the case of what's added, as `\U` and the others ask.
class CasedText {
public:
    void add(std::string_view text) {
        for (std::size_t offset = 0; offset < text.size();) {
            const DecodedCharacter decoded =
                decodeUtf8(text.data() + offset, static_cast<std::int64_t>(text.size() - offset));
            const char kind = next_ != '\0' ? std::exchange(next_, '\0') : all_;
            char32_t character = decoded.character;
            if (kind != '\0') {
                character = kind == 'U' ? uppercase(character) : lowercase(character);
            }
            // Bytes that aren't text stay as they are.
            if (character == decoded.character) {
                result_ += text.substr(offset, static_cast<std::size_t>(decoded.bytes));
            } else {
                appendUtf8(result_, character);
            }
            offset += static_cast<std::size_t>(decoded.bytes);
        }
    }

    // False for a letter that says nothing about case.
    bool take(char letter) {
        switch (letter) {
        case 'U':
        case 'L':
            all_ = letter;
            return true;
        case 'E':
            all_ = '\0';
            return true;
        case 'u':
            next_ = 'U';
            return true;
        case 'l':
            next_ = 'L';
            return true;
        default:
            return false;
        }
    }

    std::string result() { return std::move(result_); }

private:
    std::string result_;
    char all_ = '\0';
    char next_ = '\0';
};

std::optional<char> escaped(char letter) {
    switch (letter) {
    case 'n':
        return '\n';
    case 't':
        return '\t';
    case 'r':
        return '\r';
    case '$':
    case '\\':
        return letter;
    default:
        return std::nullopt;
    }
}

bool isDigit(char character) {
    return '0' <= character && character <= '9';
}

} // namespace

// A `$` that names no group is only a dollar sign, as in PHP's variables, and a backslash that starts nothing is
// only a backslash, as in its namespaces.
std::string SearchPattern::expanded(const std::vector<std::string_view>& groups, std::string_view with) const {
    CasedText text;
    for (std::size_t index = 0; index < with.size();) {
        const std::string_view rest = with.substr(index);
        if (rest[0] == '\\' && rest.size() > 1) {
            if (const std::optional<char> character = escaped(rest[1])) {
                text.add({&*character, 1});
                index += 2;
                continue;
            }
            if (text.take(rest[1])) {
                index += 2;
                continue;
            }
        }
        if (rest[0] == '$' && rest.size() > 1 && isDigit(rest[1])) {
            std::size_t group = 0;
            std::size_t digits = 0;
            // The longest number that's a group, so `$10` is the first group and a zero when there are fewer.
            while (digits + 1 < rest.size() && isDigit(rest[digits + 1])) {
                const std::size_t longer = group * 10 + static_cast<std::size_t>(rest[digits + 1] - '0');
                if (longer >= groups.size()) {
                    break;
                }
                group = longer;
                ++digits;
            }
            if (digits > 0) {
                text.add(groups[group]);
                index += digits + 1;
                continue;
            }
        }
        const std::size_t close = rest.starts_with("${") ? rest.find('}') : std::string_view::npos;
        if (close != std::string_view::npos) {
            const std::string name(rest.substr(2, close - 2));
            const auto named = names_.find(name);
            std::optional<std::size_t> group;
            if (named != names_.end()) {
                group = static_cast<std::size_t>(named->second);
            } else if (!name.empty() && name.size() < 4 && std::ranges::all_of(name, isDigit)) {
                group = static_cast<std::size_t>(std::stoi(name));
            }
            if (group && *group < groups.size()) {
                text.add(groups[*group]);
                index += close + 1;
                continue;
            }
        }
        const std::size_t length = std::min(with.find_first_of("\\$", index + 1), with.size()) - index;
        text.add(rest.substr(0, length));
        index += length;
    }
    return text.result();
}

} // namespace transom
