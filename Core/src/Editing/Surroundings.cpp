#include "Surroundings.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <utility>

namespace transom {

namespace {

constexpr std::string_view kSpaces = " \t";

TextKind placeOf(StyleId style) {
    switch (style) {
    case StyleId::Comment:
        return TextKind::Comment;
    case StyleId::String:
    case StyleId::Escape:
    case StyleId::Code:
        return TextKind::String;
    default:
        return TextKind::Code;
    }
}

} // namespace

std::size_t SurroundingLine::indent() const {
    return std::min(text.find_first_not_of(kSpaces), text.size());
}

std::string_view SurroundingLine::trimmed() const {
    const std::string_view whole = text;
    const std::size_t last = whole.find_last_not_of(kSpaces);
    return last == std::string_view::npos ? std::string_view() : whole.substr(indent(), last + 1 - indent());
}

bool isWordCharacter(char character) {
    return static_cast<unsigned char>(character) >= 0x80U ||
           classify(static_cast<unsigned char>(character)) == CharacterClass::Word;
}

std::string_view spaceBetween(std::string_view left, std::string_view right) {
    constexpr std::string_view kAfterNone = "([";
    constexpr std::string_view kBeforeNone = ")],;.";
    const bool isTight = left.empty() || right.empty() || kAfterNone.find(left.back()) != std::string_view::npos ||
                         kBeforeNone.find(right.front()) != std::string_view::npos || right.starts_with("->") ||
                         right.starts_with("?->") || (left.ends_with('{') && right.starts_with('}'));
    return isTight ? "" : " ";
}

const SurroundingLine& Surroundings::line(LineIndex index) {
    const auto known = lines_.find(index.value);
    if (known != lines_.end()) {
        return known->second;
    }
    SurroundingLine line{
        .index = index,
        .start = document_.startOf(index),
        .text = document_.text().string({.start = document_.startOf(index), .end = document_.visibleEnd(index)}),
        .kinds = {}};
    line.kinds.resize(line.text.size(), TextKind::Code);
    for (const StyleSpan& span : document_.styles(index)) {
        const auto first = std::min(static_cast<std::size_t>(span.start), line.kinds.size());
        const auto last = std::min(first + static_cast<std::size_t>(span.length), line.kinds.size());
        std::fill(line.kinds.begin() + static_cast<std::ptrdiff_t>(first),
                  line.kinds.begin() + static_cast<std::ptrdiff_t>(last), placeOf(span.style));
    }
    return lines_.emplace(index.value, std::move(line)).first->second;
}

bool Surroundings::isTooLong(LineIndex index) const {
    constexpr std::int64_t kLongest = std::int64_t{32} * 1024;
    return document_.endOf(index) - document_.startOf(index) > kLongest;
}

TextKind Surroundings::kindAt(ByteOffset offset) {
    const SurroundingLine& line = lineOf(offset);
    const std::size_t column = line.column(offset);
    if (column == 0) {
        return TextKind::Code;
    }
    const TextKind before = line.kinds[column - 1];
    if (column < line.text.size()) {
        return line.kinds[column] == before ? before : TextKind::Code;
    }
    if (before == TextKind::Comment) {
        const LanguageInfo* info = language(offset - 1);
        const bool isClosed = info != nullptr && !info->blockComment.close.empty() &&
                              std::string_view(line.text).ends_with(info->blockComment.close);
        return isClosed ? TextKind::Code : TextKind::Comment;
    }
    constexpr std::string_view kQuotes = "'\"`";
    return kQuotes.find(line.text.back()) == std::string_view::npos ? before : TextKind::Code;
}

const LanguageInfo* Surroundings::language(ByteOffset offset) {
    // A cursor at the end of a script is still in it.
    const LineIndex line = document_.lineOf(offset);
    const bool isAtEnd = offset >= document_.visibleEnd(line) && offset > document_.startOf(line);
    return document_.languageAt(isAtEnd ? offset - 1 : offset).info();
}

std::optional<ByteOffset> Surroundings::matchingBracket(ByteOffset offset) {
    const std::optional<ByteOffset> known = document_.matchingBracket(offset);
    return known ? known : searchForBracket(offset);
}

std::optional<ByteOffset> Surroundings::searchForBracket(ByteOffset offset) {
    // Far enough for what fits on a screen, and quick enough for every key.
    constexpr std::int64_t kLinesSearched = 200;
    const SurroundingLine& first = lineOf(offset);
    const std::size_t start = first.column(offset);
    if (start >= first.text.size() || first.kinds[start] != TextKind::Code) {
        return std::nullopt;
    }
    const char bracket = first.text[start];
    const std::optional<BracketKind> kind = bracketKind(bracket);
    if (!kind) {
        return std::nullopt;
    }
    const int step = kind->isOpening ? 1 : -1;
    auto place = static_cast<std::ptrdiff_t>(start) + step;
    int depth = 0;
    LineIndex index = first.index;
    for (std::int64_t searched = 0; searched < kLinesSearched; ++searched) {
        const SurroundingLine& current = line(index);
        for (; place >= 0 && std::cmp_less(place, current.text.size()); place += step) {
            const auto column = static_cast<std::size_t>(place);
            if (current.kinds[column] != TextKind::Code) {
                continue;
            }
            if (current.text[column] == bracket) {
                ++depth;
            } else if (current.text[column] == kind->partner && depth-- == 0) {
                return current.start + static_cast<std::int64_t>(place);
            }
        }
        index = index + step;
        if (index < LineIndex{0} || index >= LineIndex{lineCount()} || isTooLong(index)) {
            return std::nullopt;
        }
        place = kind->isOpening ? 0 : static_cast<std::ptrdiff_t>(line(index).text.size()) - 1;
    }
    return std::nullopt;
}

int Surroundings::indentColumns(const SurroundingLine& line) const {
    const auto assumed = assumed_.find(line.index.value);
    return assumed == assumed_.end() ? width(std::string_view(line.text).substr(0, line.indent())) : assumed->second;
}

int Surroundings::width(std::string_view spaces) const {
    const int tab = std::max(document_.indentation().tabColumns, 1);
    int columns = 0;
    for (const char character : spaces) {
        columns += character == '\t' ? tab - (columns % tab) : 1;
    }
    return columns;
}

std::string Surroundings::indentText(int columns) const {
    const Indentation indentation = document_.indentation();
    const int tab = std::max(indentation.tabColumns, 1);
    const int tabs = indentation.usesTabs ? columns / tab : 0;
    return std::string(static_cast<std::size_t>(std::max(tabs, 0)), '\t') +
           std::string(static_cast<std::size_t>(std::max(columns - (tabs * tab), 0)), ' ');
}

} // namespace transom
