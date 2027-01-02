#include "Indenter.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <array>
#include <ranges>
#include <utility>

namespace transom {

namespace {

// More lines than a block has that people can follow.
constexpr std::int64_t kLinesSearched = 500;

// HTML's, which are never closed.
constexpr std::array<std::string_view, 14> kVoidTags = {
    "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
};

std::string_view withoutSpaces(std::string_view text) {
    const std::size_t first = text.find_first_not_of(" \t");
    if (first == std::string_view::npos) {
        return {};
    }
    return text.substr(first, text.find_last_not_of(" \t") + 1 - first);
}

bool endsWithToken(std::string_view code, std::string_view token) {
    if (!code.ends_with(token)) {
        return false;
    }
    const std::size_t start = code.size() - token.size();
    if (token == ":" && start > 0 && code[start - 1] == ':') {
        return false;
    }
    return start == 0 || !isWordCharacter(token.front()) || !isWordCharacter(code[start - 1]);
}

bool isLetter(char character) {
    return (character >= 'a' && character <= 'z') || (character >= 'A' && character <= 'Z');
}

std::string_view tagName(std::string_view text) {
    const auto* const last = std::ranges::find_if(
        text, [](char letter) { return !isWordCharacter(letter) && letter != '-' && letter != '.' && letter != ':'; });
    return text.substr(0, static_cast<std::size_t>(std::distance(text.begin(), last)));
}

struct CodeWord {
    std::string_view text;
    std::size_t column = 0;
};

// The words before `end` that aren't in a string or a comment.
std::vector<CodeWord> codeWords(const SurroundingLine& line, std::size_t end) {
    std::vector<CodeWord> words;
    for (std::size_t column = 0; column < end;) {
        if (line.kinds[column] != TextKind::Code || !isWordCharacter(line.text[column])) {
            ++column;
            continue;
        }
        const std::string_view word = firstWord(std::string_view(line.text).substr(column, end - column));
        words.push_back({.text = word, .column = column});
        column += word.size();
    }
    return words;
}

// What `then` and `do` belong to.
constexpr std::array<std::string_view, 4> kBlockHeaders = {"elseif", "for", "if", "while"};

// As in a chain of calls, or a condition over several lines.
bool continuesLineAbove(std::string_view line) {
    constexpr std::array<std::string_view, 9> kOperators = {"->", "?->", "?.", "&&", "||", "?", ":", "+", "|"};
    const bool isMember = line.size() > 1 && line[0] == '.' && line[1] != '.';
    return isMember || std::ranges::any_of(kOperators, [&](std::string_view start) { return line.starts_with(start); });
}

} // namespace

std::string_view firstWord(std::string_view line) {
    if (line.starts_with("{%")) {
        line.remove_prefix(2);
        line.remove_prefix(std::min(line.find_first_not_of("-~ \t"), line.size()));
    }
    const auto* const end = std::ranges::find_if_not(line, [](char character) { return isWordCharacter(character); });
    return line.substr(0, static_cast<std::size_t>(std::distance(line.begin(), end)));
}

bool contains(std::span<const std::string_view> words, std::string_view word) {
    return std::ranges::find(words, word) != words.end();
}

Indenter::Brackets Indenter::brackets(const SurroundingLine& line, std::size_t end) {
    Brackets found;
    for (std::size_t column = 0; column < end; ++column) {
        const std::optional<BracketKind> kind = bracketKind(line.text[column]);
        if (!kind || line.kinds[column] != TextKind::Code) {
            continue;
        }
        if (kind->isOpening) {
            found.open.push_back(column);
        } else if (!found.open.empty() && line.text[found.open.back()] == kind->partner) {
            found.open.pop_back();
        } else {
            found.closing.push_back(column);
        }
    }
    return found;
}

Indenter::Tags Indenter::tags(const SurroundingLine& line, std::size_t end, const LanguageInfo& info) {
    Tags found;
    const std::string_view text = std::string_view(line.text).substr(0, end);
    bool isInTag = false;
    std::string_view name;
    bool isClosing = false;
    for (std::size_t column = 0; column < end; ++column) {
        if (line.kinds[column] != TextKind::Code) {
            continue;
        }
        const char character = text[column];
        const char next = column + 1 < end ? text[column + 1] : '\0';
        // `a<b>` is a type in TypeScript, and not a tag.
        const bool isType = info.id == "tsx" && next != '/' && column > 0 &&
                            (isWordCharacter(text[column - 1]) || text[column - 1] == ')');
        if (character == '<' && !isInTag && !isType && (isLetter(next) || next == '/' || next == '>')) {
            isInTag = true;
            isClosing = next == '/';
            name = tagName(text.substr(column + 1));
        } else if (character == '>' && column > 0 && text[column - 1] != '=' && text[column - 1] != '-') {
            const bool isSelfClosing = text[column - 1] == '/';
            if (!isInTag) {
                found.endsEarlierTag = column + 1 == end;
                found.isLastSelfClosing = isSelfClosing;
            } else if (isClosing) {
                found.open = std::max(found.open - 1, 0);
            } else if (!isSelfClosing && !(info.id != "xml" && contains(kVoidTags, name))) {
                ++found.open;
            }
            isInTag = false;
        }
    }
    // One whose attributes go on below.
    found.open += isInTag && !isClosing ? 1 : 0;
    return found;
}

std::optional<std::size_t> Indenter::openBracket(ByteOffset offset) {
    const SurroundingLine& line = around_.lineOf(offset);
    const Brackets found = brackets(line, line.column(offset));
    return found.open.empty() ? std::nullopt : std::optional(found.open.back());
}

bool Indenter::hasOpenTag(ByteOffset offset) {
    const LanguageInfo* info = around_.language(offset);
    const SurroundingLine& line = around_.lineOf(offset);
    return info != nullptr && info->hasTags && tags(line, line.column(offset), *info).open > 0;
}

const SurroundingLine* Indenter::lineAbove(LineIndex index) {
    for (std::int64_t searched = 0; searched < kLinesSearched && index > LineIndex{0}; ++searched) {
        index = index - 1;
        if (around_.isTooLong(index)) {
            return nullptr;
        }
        const SurroundingLine& line = around_.line(index);
        if (!line.isBlank()) {
            return &line;
        }
    }
    return nullptr;
}

bool Indenter::isClosedBelow(const SurroundingLine& line, std::string_view closer) {
    const int columns = around_.indentColumns(line);
    LineIndex index = line.index;
    for (std::int64_t searched = 0; searched < kLinesSearched; ++searched) {
        index = index + 1;
        if (index >= LineIndex{around_.lineCount()} || around_.isTooLong(index)) {
            return false;
        }
        const SurroundingLine& below = around_.line(index);
        if (below.isBlank()) {
            continue;
        }
        const int belowColumns = around_.indentColumns(below);
        if (belowColumns <= columns) {
            return belowColumns == columns && below.trimmed().starts_with(closer);
        }
    }
    // Too far to tell, and one bracket too few is easier to see than one too many.
    return true;
}

int Indenter::afterComment(const SurroundingLine& line, std::string_view text, int base) const {
    if (text.starts_with("/*")) {
        return text.find("*/") == std::string_view::npos ? base + 1 : base;
    }
    const bool isStarred = text.starts_with('*') && line.kinds[line.indent()] == TextKind::Comment;
    return isStarred && text.ends_with("*/") ? std::max(base - 1, 0) : base;
}

bool Indenter::opensBlock(std::string_view code, const LanguageInfo& info) const {
    if (std::ranges::any_of(info.indentAfter, [&](std::string_view token) { return endsWithToken(code, token); })) {
        return true;
    }
    const std::string_view word = firstWord(code);
    if (contains(info.outdentWords, word) && code.ends_with(':')) {
        return true;
    }
    if (!contains(info.indentWords, word)) {
        return false;
    }
    // One that also ends on the line, as in `if true; echo a; end`.
    for (std::string_view rest = code.substr(code.find(word) + word.size()); !rest.empty();) {
        const std::size_t end = rest.find("end");
        if (end == std::string_view::npos) {
            return true;
        }
        const bool startsWord = end == 0 || !isWordCharacter(rest[end - 1]);
        rest.remove_prefix(end);
        const std::string_view found = firstWord(rest);
        if (startsWord && contains(info.outdentWords, found)) {
            return false;
        }
        rest.remove_prefix(found.size());
    }
    return true;
}

// Whether the innermost bracket around a line is one that holds a list, where nothing ends each line.
bool Indenter::isInList(const SurroundingLine& line) {
    int columns = around_.indentColumns(line);
    for (const SurroundingLine* above = lineAbove(line.index); above != nullptr && columns > 0;
         above = lineAbove(above->index)) {
        if (around_.indentColumns(*above) >= columns) {
            continue;
        }
        columns = around_.indentColumns(*above);
        const Brackets found = brackets(*above, above->text.size());
        if (!found.open.empty()) {
            return above->text[found.open.back()] != '{';
        }
    }
    return false;
}

bool Indenter::isUnfinished(const SurroundingLine& line, std::size_t end) {
    while (end > 0 &&
           (line.kinds[end - 1] == TextKind::Comment || line.text[end - 1] == ' ' || line.text[end - 1] == '\t')) {
        --end;
    }
    const std::string_view code = withoutSpaces(std::string_view(line.text).substr(0, end));
    if (code.empty() || line.kinds[line.indent()] == TextKind::Comment) {
        return false;
    }
    const LanguageInfo* info = around_.language(line.start + static_cast<std::int64_t>(end));
    // Languages that look like C, whose blocks have braces.
    if (info == nullptr || info->lineComment != "//" || info->outdentWords.empty() ||
        !brackets(line, end).open.empty()) {
        return false;
    }
    constexpr std::array<std::string_view, 5> kOperators = {"&&", "||", "+", "=", "??"};
    const bool endsWithOperator = !code.ends_with("++") && std::ranges::any_of(kOperators, [&](std::string_view sign) {
        return code.ends_with(sign);
    });
    std::string_view header = code;
    header.remove_prefix(header.starts_with('}') ? std::min(header.find_first_not_of("} "), header.size()) : 0);
    constexpr std::array<std::string_view, 5> kHeaders = {"if", "else", "for", "foreach", "while"};
    const bool isHeader = contains(kHeaders, firstWord(header)) && (code.ends_with(')') || header == "else");
    if (endsWithOperator || isHeader) {
        return !isInList(line);
    }
    if (info->statementEnd.empty()) {
        return false;
    }
    constexpr std::string_view kFinished = ";{}:,";
    const bool isOther =
        code.starts_with("<?") || code.starts_with("#[") || code.ends_with("?>") || code.ends_with("=>");
    if (kFinished.find(code.back()) != std::string_view::npos || isOther) {
        return false;
    }
    // Nothing has to follow these, and a method's brace is as far out as it is.
    constexpr std::array<std::string_view, 3> kWhole = {"return", "break", "continue"};
    constexpr std::array<std::string_view, 6> kModifiers = {"public", "protected", "private",
                                                            "static", "abstract",  "final"};
    const bool isMethod = contains(kModifiers, firstWord(code)) && code.find("function ") != std::string_view::npos;
    if (contains(kWhole, code) || isMethod) {
        return false;
    }
    // What's declared here has its braces on lines of their own, at the same level.
    constexpr std::array<std::string_view, 4> kDeclared = {"class", "interface", "trait", "enum"};
    if (code.find_first_of("(=") == std::string_view::npos) {
        for (std::string_view rest = code; !rest.empty();) {
            const std::string_view word = firstWord(rest);
            if (contains(kDeclared, word)) {
                return false;
            }
            rest.remove_prefix(std::max<std::size_t>(word.size(), 1));
        }
    }
    return !isInList(line);
}

int Indenter::startOfStatement(const SurroundingLine& line) {
    const SurroundingLine* start = &line;
    for (const SurroundingLine* above = lineAbove(line.index); above != nullptr; above = lineAbove(above->index)) {
        const bool isPartOfIt = isUnfinished(*above) || continuesLineAbove(start->trimmed());
        if (!isPartOfIt || around_.indentColumns(*above) > around_.indentColumns(*start)) {
            break;
        }
        start = above;
    }
    return around_.indentColumns(*start);
}

Indenter::OpenTags Indenter::openTags(ByteOffset offset) {
    OpenTags found;
    const SurroundingLine& last = around_.lineOf(offset);
    LineIndex index = std::max(last.index - kLinesSearched, LineIndex{0});
    std::string name;
    bool isClosing = false;
    for (; index <= last.index; index = index + 1) {
        if (around_.isTooLong(index)) {
            continue;
        }
        const SurroundingLine& line = around_.line(index);
        const std::size_t end = index == last.index ? line.column(offset) : line.text.size();
        const LanguageInfo* info = around_.language(line.end());
        const bool isTypeScript = info != nullptr && info->id == "tsx";
        for (std::size_t column = 0; column < end; ++column) {
            if (line.kinds[column] != TextKind::Code) {
                continue;
            }
            const char character = line.text[column];
            const char before = column > 0 ? line.text[column - 1] : '\0';
            const char next = column + 1 < line.text.size() ? line.text[column + 1] : '\0';
            const bool isType = isTypeScript && next != '/' && (isWordCharacter(before) || before == ')');
            if (character == '<' && !isType && (isLetter(next) || next == '/' || next == '>')) {
                found.isInTag = true;
                isClosing = next == '/';
                name = tagName(std::string_view(line.text).substr(column + (isClosing ? 2 : 1)));
            } else if (character == '>' && found.isInTag && before != '=' && before != '-') {
                found.isInTag = false;
                if (isClosing) {
                    const auto open = std::ranges::find(found.names | std::views::reverse, name);
                    if (open != found.names.rend()) {
                        const std::ptrdiff_t kept = std::distance(open, found.names.rend()) - 1;
                        found.names.resize(static_cast<std::size_t>(kept));
                        found.lines.resize(static_cast<std::size_t>(kept));
                    }
                } else if (before != '/' && !contains(kVoidTags, name)) {
                    found.names.push_back(name);
                    found.lines.push_back(index);
                }
            }
        }
    }
    if (found.isInTag && !isClosing) {
        found.names.push_back(name);
        found.lines.push_back(last.index);
    }
    return found;
}

std::optional<std::string> Indenter::openedTag(ByteOffset offset) {
    const OpenTags found = openTags(offset);
    if (!found.isInTag || found.names.empty() || contains(kVoidTags, found.names.back())) {
        return std::nullopt;
    }
    return found.names.back();
}

std::optional<std::string> Indenter::enclosingTag(ByteOffset offset) {
    const OpenTags found = openTags(offset);
    if (found.isInTag || found.names.empty() ||
        isClosedBelow(around_.line(found.lines.back()), "</" + found.names.back())) {
        return std::nullopt;
    }
    return found.names.back();
}

int Indenter::after(ByteOffset offset) {
    const SurroundingLine& line = around_.lineOf(offset);
    const std::size_t end = line.column(offset);
    const std::string_view before = std::string_view(line.text).substr(0, end);
    if (withoutSpaces(before).empty()) {
        return around_.width(before);
    }
    int base = around_.indentColumns(line);
    const LanguageInfo* info = around_.language(offset);
    if (info == nullptr) {
        return base;
    }
    if (line.kinds[line.indent()] == TextKind::Comment) {
        return afterComment(line, withoutSpaces(before), base);
    }
    const Brackets found = info->brackets.empty() ? Brackets{} : brackets(line, end);
    if (!found.closing.empty() && found.closing.back() != line.indent()) {
        const ByteOffset closing = line.start + static_cast<std::int64_t>(found.closing.back());
        if (const std::optional<ByteOffset> open = around_.matchingBracket(closing)) {
            base = around_.indentColumns(around_.lineOf(*open));
        }
    }
    if (!found.open.empty()) {
        return base + step_;
    }
    std::size_t codeEnd = end;
    while (codeEnd > 0 &&
           (line.kinds[codeEnd - 1] == TextKind::Comment || withoutSpaces(before.substr(codeEnd - 1, 1)).empty())) {
        --codeEnd;
    }
    const std::string_view code = withoutSpaces(before.substr(0, codeEnd));
    if (info->hasTags) {
        const Tags inLine = tags(line, codeEnd, *info);
        if (inLine.open > 0) {
            return base + step_;
        }
        if (inLine.endsEarlierTag) {
            const SurroundingLine* start = &line;
            while (start != nullptr && tags(*start, start->text.size(), *info).open == 0) {
                start = lineAbove(start->index);
            }
            if (start != nullptr) {
                return around_.indentColumns(*start) + (inLine.isLastSelfClosing ? 0 : step_);
            }
        }
    }
    if (opensBlock(code, *info)) {
        return base + step_;
    }
    if (const std::optional<int> inside = insideBlock(line, codeEnd, base, *info)) {
        return *inside;
    }
    // What follows in a list's item lines up with it.
    if (info->id == "yaml" && code.starts_with("- ") && code.find(": ") != std::string_view::npos) {
        return base + 2;
    }
    if (info->indentationMatters) {
        return base;
    }
    if (code.ends_with(';') && found.closing.empty()) {
        return startOfStatement(line);
    }
    if (isUnfinished(line, codeEnd)) {
        // Only the first line of a statement is further out than the rest.
        const SurroundingLine* above = lineAbove(line.index);
        const bool isInStatement =
            above != nullptr && isUnfinished(*above) && around_.indentColumns(*above) < around_.indentColumns(line);
        return isInStatement ? base : base + step_;
    }
    return base;
}

Indenter::Blocks Indenter::blocks(const SurroundingLine& line, std::size_t end, const LanguageInfo& info) {
    Blocks found;
    for (const CodeWord& word : codeWords(line, end)) {
        if (contains(info.blockEnds, word.text)) {
            if (found.open.empty()) {
                ++found.closed;
            } else {
                found.open.pop_back();
            }
        }
        if (contains(info.blockStarts, word.text)) {
            found.open.push_back(word.column);
        }
    }
    return found;
}

bool Indenter::isInBlock(ByteOffset bracket, ByteOffset offset) {
    const LanguageInfo* info = around_.language(bracket);
    if (info == nullptr || info->blockStarts.empty()) {
        return false;
    }
    const SurroundingLine& first = around_.lineOf(bracket);
    const SurroundingLine& last = around_.lineOf(offset);
    int open = -static_cast<int>(blocks(first, first.column(bracket), *info).open.size());
    for (LineIndex index = first.index; index <= last.index; index = index + 1) {
        if (around_.isTooLong(index)) {
            return false;
        }
        const SurroundingLine& line = around_.line(index);
        const Blocks found = blocks(line, index == last.index ? line.column(offset) : line.text.size(), *info);
        open += static_cast<int>(found.open.size()) - (index == first.index ? 0 : found.closed);
    }
    return open > 0;
}

std::optional<int> Indenter::insideBlock(const SurroundingLine& line, std::size_t end, int base,
                                         const LanguageInfo& info) {
    if (info.blockStarts.empty()) {
        return std::nullopt;
    }
    const Blocks found = blocks(line, end, info);
    if (!found.open.empty()) {
        return startOfHeader(line, found.open.back(), info).value_or(base) + step_;
    }
    const std::vector<CodeWord> words = codeWords(line, end);
    for (const CodeWord& word : words | std::views::reverse) {
        if (contains(kBlockHeaders, word.text)) {
            return base + step_;
        }
        if (contains(info.blockStarts, word.text) || contains(info.blockEnds, word.text)) {
            break;
        }
    }
    // The end of a function's parameters, when they're over several lines.
    const Brackets closed = brackets(line, end);
    if (closed.closing.empty()) {
        return std::nullopt;
    }
    const std::optional<ByteOffset> open =
        around_.matchingBracket(line.start + static_cast<std::int64_t>(closed.closing.back()));
    if (!open) {
        return std::nullopt;
    }
    const SurroundingLine& opening = around_.lineOf(*open);
    const bool isInside = std::ssize(blocks(opening, opening.column(*open), info).open) > found.closed;
    return isInside ? std::optional(around_.indentColumns(opening) + step_) : std::nullopt;
}

std::optional<int> Indenter::startOfHeader(const SurroundingLine& line, std::size_t end, const LanguageInfo& info) {
    const std::string_view waiting = firstWord(std::string_view(line.text).substr(end));
    if (waiting != "then" && waiting != "do") {
        return std::nullopt;
    }
    const SurroundingLine* above = &line;
    for (std::int64_t searched = 0; searched < kLinesSearched && above != nullptr; ++searched) {
        const std::size_t last = above == &line ? end : above->text.size();
        const std::vector<CodeWord> words = codeWords(*above, isIn(info, *above) ? last : 0);
        for (const CodeWord& word : words | std::views::reverse) {
            if (contains(kBlockHeaders, word.text)) {
                return around_.indentColumns(*above);
            }
            if (contains(info.blockStarts, word.text) || contains(info.blockEnds, word.text)) {
                return std::nullopt;
            }
        }
        above = lineAbove(above->index);
    }
    return std::nullopt;
}

std::optional<int> Indenter::startOfBlock(LineIndex index, const LanguageInfo& info) {
    int closed = 0;
    const SurroundingLine* above = lineAbove(index);
    for (std::int64_t searched = 0; searched < kLinesSearched && above != nullptr; ++searched) {
        if (isIn(info, *above)) {
            const Blocks found = blocks(*above, above->text.size(), info);
            const int open = static_cast<int>(found.open.size());
            if (open > closed) {
                const std::size_t opener = found.open[static_cast<std::size_t>(open - closed - 1)];
                return startOfHeader(*above, opener, info).value_or(around_.indentColumns(*above));
            }
            closed += found.closed - open;
        }
        above = lineAbove(above->index);
    }
    return std::nullopt;
}

int Indenter::outdented(LineIndex index, std::string_view word, int columns, const LanguageInfo& info) {
    if (contains(info.blockEnds, word)) {
        if (const std::optional<int> start = startOfBlock(index, info)) {
            return *start;
        }
    } else if (contains(info.blockStarts, word)) {
        const SurroundingLine& line = around_.line(index);
        return startOfHeader(line, line.indent(), info).value_or(columns);
    }
    // An object can have a key named `default`, so these only count after another one.
    const bool isCase = word == "case" || word == "default";
    const SurroundingLine* above = lineAbove(index);
    constexpr std::array<std::string_view, 3> kAfterBrace = {"else", "elseif", "elif"};
    if (above != nullptr && above->trimmed().starts_with('}') && contains(kAfterBrace, word)) {
        return columns;
    }
    while (above != nullptr && around_.indentColumns(*above) >= columns) {
        above = lineAbove(above->index);
    }
    if (above == nullptr) {
        return columns;
    }
    const std::string_view opening = firstWord(above->trimmed());
    return !isCase || opening == "case" || opening == "default" ? around_.indentColumns(*above) : columns;
}

int Indenter::expected(LineIndex index) {
    const SurroundingLine* above = lineAbove(index);
    if (above == nullptr) {
        return 0;
    }
    const int columns = after(above->end());
    const SurroundingLine& line = around_.line(index);
    if (line.isBlank()) {
        return columns;
    }
    const ByteOffset start = line.start + static_cast<std::int64_t>(line.indent());
    const LanguageInfo* info = around_.language(start);
    const std::optional<BracketKind> kind = bracketKind(line.text[line.indent()]);
    if (info == nullptr || line.kinds[line.indent()] != TextKind::Code) {
        return columns;
    }
    // A brace on a line of its own is as far out as what it belongs to.
    if (kind && kind->isOpening && line.text[line.indent()] == '{' && isUnfinished(*above)) {
        return startOfStatement(*above);
    }
    if (kind && !kind->isOpening) {
        const std::optional<ByteOffset> open = around_.matchingBracket(start);
        return open ? around_.indentColumns(around_.lineOf(*open)) : std::max(columns - step_, 0);
    }
    if (info->hasTags && line.trimmed().starts_with("</")) {
        return std::max(columns - step_, 0);
    }
    const std::string_view word = firstWord(line.trimmed());
    return contains(info->outdentWords, word) ? outdented(index, word, columns, *info) : columns;
}

} // namespace transom
