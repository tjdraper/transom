#include "TransomCore/DocumentView.h"

#include "TransomCore/Characters.h"

#include "Editing/Indenter.h"
#include "Editing/Surroundings.h"
#include "Editing/YamlLists.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <optional>
#include <string>
#include <string_view>
#include <utility>

namespace transom {

namespace {

constexpr std::string_view kSpaces = " \t";
constexpr std::string_view kQuotes = "'\"`";

bool contains(std::string_view text, char character) {
    return text.find(character) != std::string_view::npos;
}

std::string_view withoutLeadingSpaces(std::string_view text) {
    return text.substr(std::min(text.find_first_not_of(kSpaces), text.size()));
}

std::string_view withoutTrailingSpaces(std::string_view text) {
    return text.substr(0, text.find_last_not_of(kSpaces) + 1);
}

bool hasBracket(const LanguageInfo& info, char character) {
    return std::ranges::any_of(info.brackets, [&](const Pair& pair) {
        return pair.open.front() == character || pair.close.front() == character;
    });
}

// Whether it's inside a string that starts on its line, going by the quotes before it.
bool isAfterOpenQuote(std::string_view before, char quote) {
    bool isOpen = false;
    for (std::size_t index = 0; index < before.size(); ++index) {
        if (before[index] == '\\') {
            ++index;
        } else if (before[index] == quote) {
            isOpen = !isOpen;
        }
    }
    return isOpen;
}

char closerOf(char opener) {
    if (opener == '<') {
        return '>';
    }
    const std::optional<BracketKind> kind = bracketKind(opener);
    return kind ? kind->partner : opener;
}

} // namespace

// What one cursor's typing comes to, with where that cursor goes, in bytes from where `range` starts.
struct DocumentView::Typed {
    ByteRange range;
    std::string text;
    std::int64_t anchor = 0;
    std::int64_t head = 0;

    static Typed plain(ByteRange range, std::string text) {
        const auto length = static_cast<std::int64_t>(text.size());
        return {.range = range, .text = std::move(text), .anchor = length, .head = length};
    }
};

void DocumentView::applyTyped(const std::vector<Typed>& typed, Document::EditKind kind) {
    std::vector<Edit> edits;
    std::vector<Selection> selections;
    std::int64_t shift = 0;
    ByteOffset previousEnd{0};
    for (const Typed& each : typed) {
        ByteRange range = each.range;
        range.start = std::max(range.start, previousEnd);
        range.end = std::max(range.end, range.start);
        previousEnd = range.end;
        const Rope text = Rope::fromText(each.text);
        const ByteOffset start = range.start + shift;
        selections.push_back({.anchor = start + each.anchor, .head = start + each.head, .goalX = {}});
        edits.push_back({.range = range, .text = text});
        shift += text.byteCount() - range.length();
    }
    applyEdits(edits, std::move(selections), kind);
}

void DocumentView::typeText(const std::string& text) {
    document_->endComposing(*this);
    if (text.size() != 1) {
        insertText(text);
        return;
    }
    Surroundings around(*document_);
    std::vector<Typed> typed;
    bool isSurrounding = false;
    for (const Selection& selection : selections_) {
        typed.push_back(typedAt(around, selection, text));
        isSurrounding = isSurrounding || typed.back().anchor != typed.back().head;
    }
    applyTyped(typed, isSurrounding ? Document::EditKind::Other : Document::EditKind::Typing);
    // Nothing was typed where every cursor only went over a bracket.
    const bool isTyped = std::ranges::any_of(typed, [](const Typed& each) { return !each.text.empty(); });
    indentTypedLines(isTyped ? Document::EditKind::Following : Document::EditKind::Other);
}

DocumentView::Typed DocumentView::typedAt(Surroundings& around, const Selection& selection,
                                          const std::string& text) const {
    const ByteRange range = selection.range();
    const char character = text.front();
    const std::optional<BracketKind> bracket = bracketKind(character);
    const bool isQuote = contains(kQuotes, character);
    if (!range.isEmpty()) {
        const bool isOpening = isQuote || character == '<' || (bracket && bracket->isOpening);
        std::string selected = rope().string(range);
        // `<` over `>=` is a change of mind.
        const bool isComparison =
            character == '<' && selected.size() <= 3 && selected.find_first_not_of("<>=!") == std::string::npos;
        if (!isOpening || isComparison) {
            return Typed::plain(range, text);
        }
        // Over a string or something in brackets, it takes the place of what's around it.
        const char first = selected.front();
        const bool isSameSort =
            isQuote ? contains(kQuotes, first) : !contains(kQuotes, first) && closerOf(first) != first;
        if (selected.size() > 1 && isSameSort && first != character && selected.back() == closerOf(first) &&
            selected.find(closerOf(first), 1) == selected.size() - 1) {
            selected = selected.substr(1, selected.size() - 2);
        }
        const auto length = static_cast<std::int64_t>(selected.size());
        const bool isForward = selection.anchor <= selection.head;
        return {.range = range,
                .text = text + selected + closerOf(character),
                .anchor = isForward ? 1 : length + 1,
                .head = isForward ? length + 1 : 1};
    }
    Typed plain = Typed::plain(range, text);
    const ByteOffset offset = range.start;
    if ((character == '>' || character == '/') && !around.isTooLong(document_->lineOf(offset))) {
        return typedTagEndAt(around, offset, character);
    }
    if ((!bracket && !isQuote) || around.isTooLong(document_->lineOf(offset))) {
        return plain;
    }
    const LanguageInfo* info = around.language(offset);
    if (info == nullptr) {
        return plain;
    }
    if (isQuote) {
        return typedQuoteAt(around, offset, character);
    }
    const SurroundingLine& line = around.lineOf(offset);
    const std::size_t column = line.column(offset);
    const char next = column < line.text.size() ? line.text[column] : '\0';
    if (!hasBracket(*info, character)) {
        return plain;
    }
    if (!bracket->isOpening) {
        const bool isOver =
            next == character && around.kindAt(offset) == TextKind::Code && around.matchingBracket(offset).has_value();
        return isOver ? Typed{.range = range, .text = {}, .anchor = 1, .head = 1} : plain;
    }
    const TextKind textKind = around.kindAt(offset);
    // `${` in a template string holds code.
    const bool startsCode = textKind == TextKind::String && character == '{' && column > 0 &&
                            line.text[column - 1] == '$' && contains(info->quotes, "`");
    const bool hasRoom = next == '\0' || contains(" \t)]},;:%<", next) || (startsCode && contains(kQuotes, next));
    if ((textKind != TextKind::Code && !startsCode) || !hasRoom) {
        return plain;
    }
    // One that already waits for it, on this line or below, needs no other.
    for (std::size_t place = column; place < line.text.size(); ++place) {
        const bool isCloser = line.kinds[place] == TextKind::Code && line.text[place] == bracket->partner;
        if (isCloser && !around.matchingBracket(line.start + static_cast<std::int64_t>(place))) {
            return plain;
        }
    }
    const bool isAtEnd = withoutLeadingSpaces(std::string_view(line.text).substr(column)).empty();
    if (isAtEnd && character == '{' &&
        Indenter(*document_, around).isClosedBelow(line, std::string(1, bracket->partner))) {
        return plain;
    }
    return {.range = range, .text = text + bracket->partner, .anchor = 1, .head = 1};
}

// Ending a tag closes it, and `</` closes the one that's open.
DocumentView::Typed DocumentView::typedTagEndAt(Surroundings& around, ByteOffset offset, char character) const {
    const std::string text(1, character);
    Typed plain = Typed::plain({.start = offset, .end = offset}, text);
    const LanguageInfo* info = around.language(offset);
    const SurroundingLine& line = around.lineOf(offset);
    const std::string_view before = std::string_view(line.text).substr(0, line.column(offset));
    const std::string_view after = std::string_view(line.text).substr(line.column(offset));
    if (info == nullptr || !info->hasTags || around.kindAt(offset) != TextKind::Code || before.empty() ||
        after.starts_with("</")) {
        return plain;
    }
    Indenter indenter(*document_, around);
    if (character == '/') {
        const std::optional<std::string> name =
            before.ends_with('<') ? indenter.enclosingTag(offset - 1) : std::nullopt;
        return name ? Typed::plain(plain.range, "/" + *name + ">") : plain;
    }
    constexpr std::string_view kNotEnding = "/=-?";
    const std::optional<std::string> name =
        contains(kNotEnding, before.back()) ? std::nullopt : indenter.openedTag(offset);
    if (!name || indenter.isClosedBelow(line, "</" + *name)) {
        return plain;
    }
    return {.range = plain.range, .text = "></" + *name + ">", .anchor = 1, .head = 1};
}

DocumentView::Typed DocumentView::typedQuoteAt(Surroundings& around, ByteOffset offset, char quote) const {
    const std::string text(1, quote);
    Typed plain = Typed::plain({.start = offset, .end = offset}, text);
    const LanguageInfo& info = *around.language(offset);
    const SurroundingLine& line = around.lineOf(offset);
    const std::size_t column = line.column(offset);
    const std::string_view before = std::string_view(line.text).substr(0, column);
    const std::string_view after = std::string_view(line.text).substr(column);
    const TextKind textKind = around.kindAt(offset);
    if (textKind == TextKind::Comment || !contains(info.quotes, text) || before.ends_with('\\')) {
        return plain;
    }
    // Python's `"""`, and others such as Swift's.
    const std::string triple(3, quote);
    if (contains(info.quotes, triple) && before.ends_with(triple.substr(1)) && !before.ends_with(triple)) {
        const bool isWaiting = after.starts_with(quote);
        return isWaiting ? plain : Typed{.range = plain.range, .text = text + triple, .anchor = 1, .head = 1};
    }
    const bool isInside = textKind == TextKind::String || isAfterOpenQuote(before, quote);
    if (after.starts_with(quote) && isInside) {
        return {.range = plain.range, .text = {}, .anchor = 1, .head = 1};
    }
    const bool isInWord = !after.empty() && (isWordCharacter(after.front()) || contains(kQuotes, after.front()));
    // As in `don't`, but not in Python's `f"`, or a tag before a template string.
    const bool endsWord = !before.empty() && isWordCharacter(before.back());
    const bool isStringLetter = info.id == "python" && endsWord && contains("fFbBrRuUtT", before.back()) &&
                                (before.size() == 1 || !isWordCharacter(before[before.size() - 2]));
    const bool isPrefix = quote == '`' || isStringLetter;
    if (isInside || isInWord || (endsWord && !isPrefix) || before.ends_with(quote)) {
        return plain;
    }
    return {.range = plain.range, .text = text + text, .anchor = 1, .head = 1};
}

// A line that starts with what ends a block moves out to where the block starts.
void DocumentView::indentTypedLines(Document::EditKind kind) {
    Surroundings around(*document_);
    Indenter indenter(*document_, around);
    std::vector<Edit> edits;
    for (const Selection& selection : selections_) {
        const LineIndex index = document_->lineOf(selection.head);
        if (selection.anchor != selection.head || around.isTooLong(index)) {
            continue;
        }
        const SurroundingLine& line = around.line(index);
        const std::string_view before = std::string_view(line.text).substr(0, line.column(selection.head));
        const std::string_view typed = withoutLeadingSpaces(before);
        const LanguageInfo* info = around.language(selection.head);
        if (typed.empty() || info == nullptr || info->brackets.empty() ||
            (!edits.empty() && edits.back().range.start == line.start)) {
            continue;
        }
        // What closes the brackets around a block comes after its end, as in `f(function() … end)`.
        const std::string_view rest = withoutLeadingSpaces(std::string_view(line.text).substr(before.size()));
        const std::optional<BracketKind> next = rest.empty() ? std::nullopt : bracketKind(rest.front());
        const bool endsBlock = contains(info->blockEnds, typed) && next && !next->isOpening;
        const bool isWord = (line.trimmed() == typed || endsBlock) && contains(info->outdentWords, firstWord(typed)) &&
                            (typed == firstWord(typed) || typed.ends_with(':') || typed.starts_with("{%"));
        const std::optional<BracketKind> kind = bracketKind(typed.front());
        const bool isCloser = typed.size() == 1 && kind && !kind->isOpening;
        const bool isBrace = line.trimmed().starts_with('{') && typed == "{";
        const bool isTag = info->hasTags && typed.starts_with("</") && line.trimmed() == typed;
        const bool startsMember = typed == "->" || typed == "?->" || typed == ".";
        if (startsMember) {
            indentMember(around, line, edits);
            continue;
        }
        if (!isWord && !isCloser && !isBrace && !isTag) {
            continue;
        }
        const SurroundingLine* above = indenter.lineAbove(index);
        // One that was indented by hand stays as it is.
        if (above == nullptr || (!isCloser && around.indentColumns(line) != indenter.after(above->end()))) {
            continue;
        }
        const std::string indent = around.indentText(indenter.expected(index));
        const std::string_view current = std::string_view(line.text).substr(0, line.indent());
        if (indent != current) {
            edits.push_back(
                {.range = {.start = line.start, .end = line.start + static_cast<std::int64_t>(line.indent())},
                 .text = Rope::fromText(indent)});
        }
    }
    if (!edits.empty()) {
        applyEdits(edits, kind);
    }
}

// Whether what ends a comment that starts before `offset` comes before another one starts.
bool DocumentView::isCommentClosed(ByteOffset offset) const {
    constexpr std::int64_t kSearched = std::int64_t{64} * 1024;
    const std::string below = rope().string({.start = offset, .end = offset + kSearched});
    const std::size_t end = below.find("*/");
    return end != std::string::npos && end < below.find("/*");
}

// Going on with the line above further in, as in a chain of calls.
void DocumentView::indentMember(Surroundings& around, const SurroundingLine& line, std::vector<Edit>& edits) const {
    Indenter indenter(*document_, around);
    const LanguageInfo* info = around.language(line.start);
    const SurroundingLine* above = indenter.lineAbove(line.index);
    // In CSS, a dot starts a selector.
    if (info == nullptr || info->lineComment != "//" || info->outdentWords.empty() || above == nullptr) {
        return;
    }
    const std::string_view code = above->trimmed();
    constexpr std::string_view kNotGoingOn = ";{}(,[:";
    const bool isMember = code.starts_with("->") || code.starts_with("?->") || code.starts_with('.');
    const int columns = around.indentColumns(*above);
    if (isMember || contains(kNotGoingOn, code.back()) || above->kinds[above->indent()] == TextKind::Comment ||
        around.indentColumns(line) != columns) {
        return;
    }
    edits.push_back({.range = {.start = line.start, .end = line.start + static_cast<std::int64_t>(line.indent())},
                     .text = Rope::fromText(around.indentText(columns + indenter.step()))});
}

void DocumentView::insertNewline() {
    document_->endComposing(*this);
    Surroundings around(*document_);
    std::vector<Typed> typed;
    typed.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        typed.push_back(newlineAt(around, selection));
    }
    applyTyped(typed, Document::EditKind::Other);
}

DocumentView::Typed DocumentView::newlineAt(Surroundings& around, const Selection& selection) const {
    const ByteRange range = selection.range();
    const std::string ending(Document::lineBreak(document_->lineEnding()));
    const LineIndex index = document_->lineOf(range.start);
    if (around.isTooLong(index) || around.isTooLong(document_->lineOf(range.end))) {
        return Typed::plain(range, ending);
    }
    const SurroundingLine& line = around.line(index);
    const std::string_view before = std::string_view(line.text).substr(0, line.column(range.start));
    const std::string_view trimmed = withoutLeadingSpaces(before);
    const std::string leading(before.substr(0, before.size() - trimmed.size()));
    const LanguageInfo* info = around.language(range.start);
    if (trimmed.empty() || info == nullptr) {
        return Typed::plain(range, ending + leading);
    }

    const SurroundingLine& lastLine = around.lineOf(range.end);
    const std::string_view after = std::string_view(lastLine.text).substr(lastLine.column(range.end));
    const std::string_view rest = withoutLeadingSpaces(after);
    // What moves to the new line gets its indentation there.
    const ByteRange replaced{.start = range.start,
                             .end = range.end + static_cast<std::int64_t>(after.size() - rest.size())};
    // Text the cursor goes in front of.
    const auto withBelow = [&](std::string text, const std::string& below) {
        Typed typed = Typed::plain(replaced, std::move(text));
        typed.text += below;
        return typed;
    };

    if (info->id == "markdown") {
        return newlineInMarkdown(range, before, ending);
    }
    const bool isInComment = around.kindAt(range.start) == TextKind::Comment;
    if (info->blockComment.open == "/*" && trimmed.find("*/") == std::string_view::npos) {
        if (trimmed.starts_with("/*")) {
            const std::string start = ending + leading + " * ";
            const std::string end = ending + leading + " */";
            if (rest.starts_with("*/")) {
                return withBelow(start, ending + leading + " ");
            }
            if (isCommentClosed(range.end)) {
                return withBelow(start, {});
            }
            Typed closed = withBelow(start, std::string(rest) + end);
            closed.range.end = closed.range.end + static_cast<std::int64_t>(rest.size());
            return closed;
        }
        if (trimmed.starts_with('*') && line.kinds[line.indent()] == TextKind::Comment) {
            return withBelow(ending + leading + (rest.starts_with("*/") ? "" : "* "), {});
        }
    }
    const std::string marker(info->lineComment);
    if (isInComment && !marker.empty() && !rest.empty()) {
        const auto comment = std::ranges::find(line.kinds, TextKind::Comment);
        const auto start = static_cast<std::size_t>(std::distance(line.kinds.begin(), comment));
        const std::string_view opening = before.substr(std::min(start, before.size()));
        if (opening.starts_with(marker) && !isLongComment(opening, *info)) {
            const std::string_view content = before.substr(start + marker.size());
            const std::string spacing(content.substr(0, content.size() - withoutLeadingSpaces(content).size()));
            const bool isAlone = start == line.indent();
            return withBelow(ending + leading + marker + (isAlone ? spacing : " "), {});
        }
    }
    if (info->id == "yaml" && line.kinds[line.indent()] == TextKind::Code) {
        const auto newline = newlineInYamlList(trimmed, rest.empty(), document_->indentation().columns);
        if (newline && newline->endsList) {
            const auto removed = static_cast<std::int64_t>(trimmed.size());
            return Typed::plain({.start = range.start - removed, .end = replaced.end}, newline->start);
        }
        if (newline) {
            return withBelow(ending + leading + newline->start, {});
        }
    }
    if (around.kindAt(range.start) != TextKind::Code) {
        return Typed::plain(range, ending + leading);
    }

    Indenter indenter(*document_, around);
    const int columns = indenter.after(range.start);
    const std::string inner = ending + around.indentText(columns);
    const std::optional<BracketKind> closer = rest.empty() ? std::nullopt : bracketKind(rest.front());
    const std::optional<std::size_t> open = indenter.openBracket(range.start);
    const std::string_view beforeSpaces = withoutTrailingSpaces(before);
    const std::string outer = ending + around.indentText(std::max(columns - indenter.step(), 0));
    if (closer && !closer->isOpening) {
        const ByteOffset place = lastLine.start + static_cast<std::int64_t>(lastLine.text.size() - rest.size());
        const std::optional<ByteOffset> match = around.matchingBracket(place);
        if (match && *match < range.start && indenter.isInBlock(*match, range.start)) {
            return withBelow(inner, {});
        }
        if (open && line.text[*open] == closer->partner) {
            const bool isBetween = *open + 1 == beforeSpaces.size();
            return isBetween ? withBelow(inner, outer) : withBelow(outer, {});
        }
        if (match && range.isEmpty()) {
            return withBelow(ending + around.indentText(around.indentColumns(around.lineOf(*match))), {});
        }
    }
    const bool endsBlock = (contains(info->outdentWords, firstWord(rest)) && rest.starts_with("{%")) ||
                           contains(info->blockEnds, firstWord(rest));
    if (endsBlock && columns > around.indentColumns(line)) {
        return withBelow(outer, {});
    }
    if (rest.starts_with("</") && indenter.hasOpenTag(range.start)) {
        return beforeSpaces.ends_with('>') ? withBelow(inner, outer) : withBelow(outer, {});
    }
    const bool isUnclosed = rest.empty() && open && *open + 1 == beforeSpaces.size() && line.text[*open] == '{' &&
                            hasBracket(*info, '{') && !indenter.isClosedBelow(line, "}");
    return withBelow(inner, isUnclosed ? outer + "}" : std::string());
}

// Goes on with a list or a quote, and ends one that has nothing in its last item.
DocumentView::Typed DocumentView::newlineInMarkdown(ByteRange range, std::string_view before,
                                                    const std::string& ending) const {
    const std::string_view text = withoutLeadingSpaces(before);
    const std::string leading(before.substr(0, before.size() - text.size()));
    std::string marker;
    if (text.starts_with("- ") || text.starts_with("* ") || text.starts_with("+ ") || text.starts_with("> ")) {
        marker = text.substr(0, 2);
    } else {
        const std::size_t digits = std::min(text.find_first_not_of("0123456789"), text.size());
        const std::string_view after = text.substr(digits);
        if (digits > 0 && digits < 9 && (after.starts_with(". ") || after.starts_with(") "))) {
            marker =
                std::to_string(std::stoi(std::string(text.substr(0, digits))) + 1) + std::string(after.substr(0, 2));
        }
    }
    if (marker.empty()) {
        return Typed::plain(range, ending + leading);
    }
    const std::string_view content = text.substr(std::min(text.find(' ') + 1, text.size()));
    if (withoutLeadingSpaces(content).empty()) {
        return Typed::plain({.start = range.start - static_cast<std::int64_t>(before.size()), .end = range.end},
                            leading);
    }
    const bool isTask = content.starts_with("[ ] ") || content.starts_with("[x] ");
    return Typed::plain(range, ending + leading + marker + (isTask ? "[ ] " : ""));
}

void DocumentView::splitLine() {
    document_->endComposing(*this);
    Surroundings around(*document_);
    std::vector<Typed> typed;
    typed.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        typed.push_back(newlineAt(around, selection));
        typed.back().anchor = 0;
        typed.back().head = 0;
    }
    applyTyped(typed, Document::EditKind::Other);
}

void DocumentView::startNewLine(bool isAbove) {
    document_->endComposing(*this);
    if (!isAbove) {
        for (Selection& selection : selections_) {
            selection.head = document_->visibleEnd(document_->lineOf(selection.head));
            selection.anchor = selection.head;
        }
        normalizeSelections();
        insertNewline();
        return;
    }
    Surroundings around(*document_);
    Indenter indenter(*document_, around);
    std::vector<Typed> typed;
    for (const LineBlock& block : lineBlocks()) {
        const SurroundingLine& line = around.line(block.first);
        const std::string indent =
            line.isBlank() ? around.indentText(indenter.expected(block.first)) : line.text.substr(0, line.indent());
        Typed above = Typed::plain({.start = line.start, .end = line.start}, indent);
        above.text += Document::lineBreak(document_->lineEnding());
        typed.push_back(std::move(above));
    }
    applyTyped(typed, Document::EditKind::Other);
}

void DocumentView::removeBackward() {
    document_->endComposing(*this);
    Surroundings around(*document_);
    std::vector<Typed> typed;
    typed.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        typed.push_back(removedBackwardAt(around, selection));
    }
    applyTyped(typed, Document::EditKind::Deleting);
}

DocumentView::Typed DocumentView::removedBackwardAt(Surroundings& around, const Selection& selection) const {
    const ByteRange range = selection.range();
    if (!range.isEmpty()) {
        return Typed::plain(range, {});
    }
    const ByteOffset offset = range.start;
    Typed plain = Typed::plain({.start = previousCharacterBoundary(rope(), offset), .end = offset}, {});
    const LineIndex index = document_->lineOf(offset);
    if (around.isTooLong(index)) {
        return plain;
    }
    const SurroundingLine& line = around.line(index);
    const LanguageInfo* info = around.language(offset);
    const std::size_t column = line.column(offset);
    if (info == nullptr || column == 0) {
        return plain;
    }
    if (column > line.indent()) {
        const char before = line.text[column - 1];
        const char next = column < line.text.size() ? line.text[column] : '\0';
        const std::optional<BracketKind> kind = bracketKind(before);
        const ByteOffset opening = offset - 1;
        const bool isPair = kind && kind->isOpening && next == kind->partner && hasBracket(*info, before) &&
                            around.matchingBracket(opening).value_or(offset) == offset;
        const bool isEmptyString = contains(kQuotes, before) && next == before &&
                                   contains(info->quotes, std::string(1, before)) &&
                                   !isAfterOpenQuote(std::string_view(line.text).substr(0, column - 1), before);
        return isPair || isEmptyString ? Typed::plain({.start = opening, .end = offset + 1}, {}) : plain;
    }

    const int columns = around.indentColumns(line);
    const std::string_view before = std::string_view(line.text).substr(0, column);
    if (info->indentationMatters) {
        const int step = std::max(document_->indentation().columns, 1);
        const int kept = (std::max(around.width(before) - 1, 0) / step) * step;
        return Typed::plain({.start = line.start, .end = offset}, around.indentText(kept));
    }
    if (info->brackets.empty() || info->id == "markdown") {
        return plain;
    }
    const ByteRange leading{.start = line.start, .end = line.start + static_cast<std::int64_t>(line.indent())};
    const int expected = Indenter(*document_, around).expected(index);
    if (columns > expected) {
        return Typed::plain(leading, around.indentText(expected));
    }
    if (index == LineIndex{0}) {
        return Typed::plain(leading, {});
    }
    // As far in as it belongs, so there's nothing to do but go back to the line above.
    const SurroundingLine& above = around.line(index - 1);
    if (above.isBlank()) {
        return Typed::plain({.start = above.start, .end = leading.end}, around.indentText(expected));
    }
    const std::string_view kept = withoutTrailingSpaces(above.text);
    return Typed::plain({.start = above.start + static_cast<std::int64_t>(kept.size()), .end = leading.end},
                        std::string(spaceBetween(kept, withoutLeadingSpaces(line.text))));
}

void DocumentView::insertIndent() {
    document_->endComposing(*this);
    const bool isOverText = std::ranges::any_of(selections_, [&](const Selection& selection) {
        return rope().string(selection.range()).find_first_not_of(" \t\r\n") != std::string::npos;
    });
    if (isOverText) {
        indentLines();
        return;
    }
    const Indentation indentation = document_->indentation();
    std::vector<Typed> typed;
    typed.reserve(selections_.size());
    for (const Selection& selection : selections_) {
        const ByteRange range = selection.range();
        std::string indent = "\t";
        if (!indentation.usesTabs) {
            const LayoutMetrics columns{
                .cellWidth = 1, .wideWidth = 2, .tabColumns = indentation.tabColumns, .wrapWidth = 0};
            const ByteOffset lineStart = rope().lineStart(rope().line(range.start));
            const auto column =
                static_cast<int>(measureWidth(rope(), {.start = lineStart, .end = range.start}, 0, columns));
            indent = std::string(static_cast<std::size_t>(indentation.columns - (column % indentation.columns)), ' ');
        }
        typed.push_back(Typed::plain(range, std::move(indent)));
    }
    applyTyped(typed, Document::EditKind::Typing);
}

} // namespace transom
