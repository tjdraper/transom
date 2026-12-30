#include "TransomCore/EditorConfig.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <charconv>
#include <cstddef>
#include <functional>
#include <ranges>
#include <string_view>
#include <utility>

namespace transom {

namespace {

constexpr std::string_view kSpaces = " \t\r";

std::string_view trimmed(std::string_view text) {
    const std::size_t first = text.find_first_not_of(kSpaces);
    return first == std::string_view::npos ? std::string_view()
                                           : text.substr(first, text.find_last_not_of(kSpaces) + 1 - first);
}

std::string lowercased(std::string_view text) {
    std::string result(text);
    std::ranges::transform(result, result.begin(), [](char character) {
        return character >= 'A' && character <= 'Z' ? static_cast<char>(character - 'A' + 'a') : character;
    });
    return result;
}

std::optional<std::int64_t> numberIn(std::string_view text) {
    const std::string digits(text);
    std::int64_t number = 0;
    const char* const end = digits.data() + digits.size();
    const auto [stopped, error] = std::from_chars(digits.data(), end, number);
    return error == std::errc() && stopped == end ? std::optional(number) : std::nullopt;
}

struct Glob {
    enum class Kind : std::uint8_t { Text, AnyCharacter, AnyInFolder, Anything, AnyFolders, Set, Choice, Range };
    struct Part {
        Kind kind = Kind::Text;
        std::string text;
        bool isNegated = false;
        std::vector<Glob> choices;
        std::int64_t least = 0;
        std::int64_t most = 0;
    };
    std::vector<Part> parts;
};

class GlobParser {
public:
    explicit GlobParser(std::string_view pattern) : pattern_(pattern) {}

    Glob parse(bool isInBraces) {
        Glob glob;
        while (place_ < pattern_.size()) {
            const char character = pattern_[place_];
            if (isInBraces && (character == ',' || character == '}')) {
                break;
            }
            if (character == '*') {
                parseStar(glob);
            } else if (character == '?') {
                add(glob, Glob::Kind::AnyCharacter);
                ++place_;
            } else if (!parseBracket(glob, character)) {
                place_ += character == '\\' && place_ + 1 < pattern_.size() ? 1 : 0;
                addText(glob, pattern_[place_]);
                ++place_;
            }
        }
        return glob;
    }

private:
    static Glob::Part& add(Glob& glob, Glob::Kind kind) {
        glob.parts.emplace_back().kind = kind;
        return glob.parts.back();
    }

    static void addText(Glob& glob, char character) {
        if (glob.parts.empty() || glob.parts.back().kind != Glob::Kind::Text) {
            add(glob, Glob::Kind::Text);
        }
        glob.parts.back().text.push_back(character);
    }

    void parseStar(Glob& glob) {
        const std::string_view rest = pattern_.substr(place_);
        if (!rest.starts_with("**")) {
            add(glob, Glob::Kind::AnyInFolder);
            ++place_;
            return;
        }
        // `a/**/b` is also `a/b`.
        const bool isFolders = rest.starts_with("**/") && !glob.parts.empty() && glob.parts.back().text.ends_with('/');
        add(glob, isFolders ? Glob::Kind::AnyFolders : Glob::Kind::Anything);
        place_ += isFolders ? 3 : 2;
    }

    // A bracket that starts neither is only a bracket.
    bool parseBracket(Glob& glob, char character) {
        return (character == '[' && parseSet(glob)) || (character == '{' && parseBraces(glob));
    }

    bool parseSet(Glob& glob) {
        std::size_t end = place_ + 1;
        const bool isNegated = end < pattern_.size() && pattern_[end] == '!';
        end += isNegated ? 1 : 0;
        std::string characters;
        for (; end < pattern_.size() && pattern_[end] != ']'; ++end) {
            end += pattern_[end] == '\\' && end + 1 < pattern_.size() ? 1 : 0;
            characters.push_back(pattern_[end]);
        }
        // Without its end, or with a folder in it, the bracket is only a bracket.
        if (end >= pattern_.size() || characters.empty() || characters.find('/') != std::string::npos) {
            return false;
        }
        Glob::Part& set = add(glob, Glob::Kind::Set);
        set.text = std::move(characters);
        set.isNegated = isNegated;
        place_ = end + 1;
        return true;
    }

    bool parseBraces(Glob& glob) {
        constexpr int kDeepest = 16;
        const std::size_t start = place_;
        const std::size_t end = pattern_.find('}', start);
        if (end == std::string_view::npos || depth_ >= kDeepest) {
            return false;
        }
        const std::string_view inside = pattern_.substr(start + 1, end - start - 1);
        const std::size_t dots = inside.find("..");
        if (dots != std::string_view::npos) {
            const auto first = numberIn(inside.substr(0, dots));
            const auto second = numberIn(inside.substr(dots + 2));
            if (first && second) {
                Glob::Part& range = add(glob, Glob::Kind::Range);
                range.least = std::min(*first, *second);
                range.most = std::max(*first, *second);
                place_ = end + 1;
                return true;
            }
        }
        std::vector<Glob> choices;
        ++depth_;
        do {
            ++place_;
            choices.push_back(parse(true));
        } while (place_ < pattern_.size() && pattern_[place_] == ',');
        --depth_;
        // `{one}` is a name with braces in it, and so is one that never ends.
        if (place_ >= pattern_.size() || choices.size() < 2) {
            place_ = start;
            return false;
        }
        ++place_;
        add(glob, Glob::Kind::Choice).choices = std::move(choices);
        return true;
    }

    std::string_view pattern_;
    std::size_t place_ = 0;
    int depth_ = 0;
};

// Gives up on a pattern that takes too many tries, since a project's file could be made to take forever.
class GlobMatcher {
public:
    bool matches(const Glob& glob, std::string_view path) {
        return match(glob.parts, 0, path, [](std::string_view rest) { return rest.empty(); });
    }

private:
    using Rest = std::function<bool(std::string_view)>;

    bool match(const std::vector<Glob::Part>& parts, std::size_t index, std::string_view path, const Rest& rest) {
        constexpr int kMostTries = 20000;
        if (++tries_ > kMostTries) {
            return false;
        }
        if (index == parts.size()) {
            return rest(path);
        }
        const Glob::Part& part = parts[index];
        const auto next = [&](std::size_t taken) { return match(parts, index + 1, path.substr(taken), rest); };
        switch (part.kind) {
        case Glob::Kind::Text:
            return path.starts_with(part.text) && next(part.text.size());
        case Glob::Kind::AnyCharacter:
            return !path.empty() && path.front() != '/' && next(characterLength(path));
        case Glob::Kind::Set: {
            const bool isOne = !path.empty() && path.front() != '/' && isInSet(part.text, path) != part.isNegated;
            return isOne && next(characterLength(path));
        }
        case Glob::Kind::AnyInFolder:
        case Glob::Kind::Anything: {
            const std::size_t end =
                part.kind == Glob::Kind::Anything ? path.size() : std::min(path.find('/'), path.size());
            for (std::size_t taken = 0; taken <= end; ++taken) {
                if (next(taken)) {
                    return true;
                }
            }
            return false;
        }
        case Glob::Kind::AnyFolders: {
            for (std::size_t taken = 0; taken != std::string_view::npos;) {
                if (next(taken)) {
                    return true;
                }
                const std::size_t slash = path.find('/', taken);
                taken = slash == std::string_view::npos ? slash : slash + 1;
            }
            return false;
        }
        case Glob::Kind::Choice:
            return std::ranges::any_of(part.choices, [&](const Glob& choice) {
                return match(choice.parts, 0, path,
                             [&](std::string_view left) { return match(parts, index + 1, left, rest); });
            });
        case Glob::Kind::Range: {
            std::size_t end = path.starts_with('-') ? 1 : 0;
            while (end < path.size() && path[end] >= '0' && path[end] <= '9') {
                ++end;
            }
            const std::optional<std::int64_t> number = numberIn(path.substr(0, end));
            return number && *number >= part.least && *number <= part.most && next(end);
        }
        }
        return false;
    }

    static std::size_t characterLength(std::string_view path) {
        return static_cast<std::size_t>(decodeUtf8(path.data(), static_cast<std::int64_t>(path.size())).bytes);
    }

    static bool isInSet(std::string_view set, std::string_view path) {
        const char32_t character = decodeUtf8(path.data(), static_cast<std::int64_t>(path.size())).character;
        std::vector<char32_t> characters;
        for (std::size_t place = 0; place < set.size();) {
            const DecodedCharacter decoded =
                decodeUtf8(set.data() + place, static_cast<std::int64_t>(set.size() - place));
            characters.push_back(decoded.character);
            place += static_cast<std::size_t>(decoded.bytes);
        }
        for (std::size_t index = 0; index < characters.size(); ++index) {
            if (index + 2 < characters.size() && characters[index + 1] == '-') {
                if (character >= characters[index] && character <= characters[index + 2]) {
                    return true;
                }
                index += 2;
            } else if (characters[index] == character) {
                return true;
            }
        }
        return false;
    }

    int tries_ = 0;
};

} // namespace

bool editorConfigMatches(const std::string& pattern, const std::string& path) {
    std::string whole = pattern;
    if (whole.find('/') == std::string::npos) {
        whole.insert(0, "/**/");
    } else if (!whole.starts_with('/')) {
        whole.insert(0, "/");
    }
    return GlobMatcher().matches(GlobParser(whole).parse(false), "/" + path);
}

void EditorConfig::addFile(const std::string& path, const std::string& text) {
    if (isComplete_) {
        return;
    }
    File file{.folder = path.substr(0, path.rfind('/') + 1), .sections = {}};
    std::string_view rest = text;
    rest.remove_prefix(rest.starts_with("\xEF\xBB\xBF") ? 3 : 0);
    while (!rest.empty()) {
        const std::size_t end = std::min(rest.find('\n'), rest.size());
        const std::string_view line = trimmed(rest.substr(0, end));
        rest.remove_prefix(std::min(end + 1, rest.size()));
        if (line.empty() || line.starts_with('#') || line.starts_with(';')) {
            continue;
        }
        if (line.starts_with('[')) {
            const std::size_t last = line.rfind(']');
            // One that isn't closed covers nothing, but what's under it isn't the section's above it either.
            file.sections.push_back(
                {.pattern = last == std::string_view::npos ? std::string() : std::string(line.substr(1, last - 1)),
                 .values = {}});
            continue;
        }
        const std::size_t equals = line.find('=');
        if (equals == std::string_view::npos) {
            continue;
        }
        const std::string name = lowercased(trimmed(line.substr(0, equals)));
        const std::string_view value = trimmed(line.substr(equals + 1));
        if (!file.sections.empty()) {
            file.sections.back().values.emplace_back(name, value);
        } else if (name == "root") {
            isComplete_ = lowercased(value) == "true";
        }
    }
    files_.push_back(std::move(file));
}

EditorConfigSettings EditorConfig::settings(const std::string& path) const {
    std::map<std::string, std::string> values;
    for (const File& file : files_ | std::views::reverse) {
        if (!path.starts_with(file.folder)) {
            continue;
        }
        const std::string inside = path.substr(file.folder.size());
        for (const Section& section : file.sections) {
            if (!section.pattern.empty() && editorConfigMatches(section.pattern, inside)) {
                for (const auto& [name, value] : section.values) {
                    values[name] = value;
                }
            }
        }
    }
    return EditorConfigSettings(std::move(values));
}

EditorConfigSettings::EditorConfigSettings(std::map<std::string, std::string> values) : values_(std::move(values)) {
    const std::string ending = word("end_of_line");
    if (ending == "lf" || ending == "crlf") {
        lineEnding_ = ending == "crlf" ? LineEnding::CrLf : LineEnding::Lf;
    }
    const std::string charset = word("charset");
    if (charset == "latin1") {
        encoding_ = "latin-1";
    } else if (charset == "utf-8" || charset == "utf-8-bom" || charset == "utf-16le" || charset == "utf-16be") {
        encoding_ = charset;
    }
}

// Only the first word, since many files have a comment after a value, as older versions of the format let them.
std::string EditorConfigSettings::word(const std::string& name) const {
    const auto found = values_.find(name);
    if (found == values_.end()) {
        return {};
    }
    const std::string_view value = found->second;
    return lowercased(value.substr(0, value.find_first_of(kSpaces)));
}

std::optional<int> EditorConfigSettings::number(const std::string& name) const {
    constexpr std::int64_t kMost = 32;
    const std::optional<std::int64_t> found = numberIn(word(name));
    return found && *found > 0 && *found <= kMost ? std::optional(static_cast<int>(*found)) : std::nullopt;
}

std::int32_t EditorConfigSettings::maxLineLength(std::int32_t found) const {
    constexpr std::int64_t kMost = 1000;
    const std::string value = word("max_line_length");
    if (value == "off") {
        return 0;
    }
    const std::optional<std::int64_t> length = numberIn(value);
    return length && *length > 0 && *length <= kMost ? static_cast<std::int32_t>(*length) : found;
}

Indentation EditorConfigSettings::indentation(Indentation found) const {
    const std::string style = word("indent_style");
    const bool isTab = word("indent_size") == "tab" || (style == "tab" && !number("indent_size"));
    const std::optional<int> tabWidth = number("tab_width");
    const std::optional<int> size = isTab ? tabWidth : number("indent_size");
    if (style == "tab" || style == "space") {
        found.usesTabs = style == "tab";
    }
    found.columns = size.value_or(found.columns);
    found.tabColumns = tabWidth.value_or(size.value_or(found.tabColumns));
    // A tab is one level, however wide it shows, unless the file says how both should be.
    if (isTab && found.usesTabs) {
        found.columns = found.tabColumns;
    }
    return found;
}

std::string EditorConfigSettings::encodingToSaveIn(const Rope& text, const std::string& current) const {
    if (encoding_.empty() || encoding_ == current) {
        return {};
    }
    bool isAscii = true;
    bool isLatin = true;
    for (ByteOffset offset{0}; offset < text.endOffset();) {
        const std::string_view chunk = text.chunk(offset).text;
        for (const char character : chunk) {
            const auto byte = static_cast<unsigned char>(character);
            isAscii = isAscii && byte < 0x80U;
            // Latin-1 ends at U+00FF, whose first byte in UTF-8 is C3.
            isLatin = isLatin && byte <= 0xC3U;
        }
        offset = offset + static_cast<std::int64_t>(chunk.size());
    }
    const auto isPlain = [](const std::string& encoding) { return encoding == "utf-8" || encoding == "latin-1"; };
    const bool isSame = isAscii && isPlain(encoding_) && isPlain(current);
    return isSame || (encoding_ == "latin-1" && !isLatin) ? std::string() : encoding_;
}

SaveRules EditorConfigSettings::saveRules() const {
    return {.trimsLineEnds = word("trim_trailing_whitespace") == "true",
            .endsWithNewline = word("insert_final_newline") == "true",
            .convertsLineEndings = lineEnding_.has_value(),
            .lineEnding = lineEnding_.value_or(LineEnding::Lf)};
}

} // namespace transom
