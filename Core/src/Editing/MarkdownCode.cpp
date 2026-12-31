#include "MarkdownCode.h"

#include "MarkdownBlockFormat.h"
#include "MarkdownShapes.h"

#include <algorithm>
#include <iterator>
#include <utility>
#include <vector>

namespace transom {

// MARK: Finding a block

std::optional<MarkdownCode::Fences> MarkdownCode::fencesAt(std::size_t place) const {
    std::optional<Fences> found;
    visitAll([&](NodeId id) {
        const Node& node = tree_[id];
        const Line first = lineAt(startOf(node));
        if (node.kind != NodeKind::CodeBlock || !node.isFenced || place < startOf(node) ||
            place > lineAt(endOf(node)).end) {
            return;
        }
        Fences fences;
        fences.id = id;
        fences.opening = startOf(node);
        fences.info = fences.opening + static_cast<std::size_t>(node.fenceLength);
        fences.infoEnd = first.end;
        const Line last = lineAt(endOf(node));
        fences.end = last.end;
        fences.isClosed = isClosed(node);
        fences.closing = last.end;
        if (fences.isClosed) {
            fences.closing = text_.find(node.fence, inside(last, node.parent).end);
        }
        fences.prefix = prefixOf(first, inside(first, node.parent));
        found = std::move(fences);
    });
    return found;
}

std::size_t MarkdownCode::codeStart(const Fences& fences, const Line& line) const {
    const Node& node = tree_[fences.id];
    std::size_t start = inside(line, node.parent).end;
    for (int left = node.fenceOffset; left > 0 && start < line.end && text_[start] == ' '; --left) {
        ++start;
    }
    return std::min(start, line.end);
}

std::string MarkdownCode::withPrefixes(const Fences& fences, std::string_view text) const {
    std::string result;
    for (std::size_t start = 0; start <= text.size();) {
        const std::size_t newline = std::min(text.find('\n', start), text.size());
        std::string_view line = text.substr(start, newline - start);
        if (newline < text.size() && line.ends_with('\r')) {
            line.remove_suffix(1);
        }
        result += start == 0 ? "" : lineBreak_ + fences.prefix;
        result += line;
        start = newline + 1;
    }
    return result;
}

// MARK: Typing

bool MarkdownCode::keepsFences(const Fences& fences, const FormattedMarkdown& change) const {
    std::vector<MarkdownShape> before = markdownShapes(text_);
    const std::string text = applied(text_, change.changes);
    std::vector<MarkdownShape> after = markdownShapes(text);
    const auto block = std::ranges::find(before, fences.opening, &MarkdownShape::start);
    if (block == before.end() || before.size() != after.size()) {
        return false;
    }
    MarkdownShape& changed = after[static_cast<std::size_t>(block - before.begin())];
    // It has to end as far from the end of the file as it did.
    if (changed.isTable || changed.isClosed != block->isClosed ||
        text.size() - changed.end != text_.size() - block->end) {
        return false;
    }
    changed.rows = block->rows;
    return std::ranges::equal(
        before, after, [](const MarkdownShape& left, const MarkdownShape& right) { return left.saysTheSame(right); });
}

// Whether code that's to be text has no fence of its own that would take in what's below it.
bool MarkdownCode::isApartWithout(const Fences& fences, const FormattedMarkdown& change) const {
    const std::vector<MarkdownShape> before = markdownShapes(text_);
    const std::vector<MarkdownShape> after = markdownShapes(applied(text_, change.changes));
    const auto block = std::ranges::find(before, fences.opening, &MarkdownShape::start);
    const auto below = before.end() - std::min(block + 1, before.end());
    const auto isSame = [](const MarkdownShape& left, const MarkdownShape& right) { return left.saysTheSame(right); };
    const auto isOpen = [](const MarkdownShape& shape) { return !shape.isTable && !shape.isClosed; };
    return std::ssize(after) + 1 >= std::ssize(before) &&
           std::equal(before.end() - below, before.end(), after.end() - below, isSame) &&
           std::ranges::count_if(after, isOpen) <= std::ranges::count_if(before, isOpen);
}

bool MarkdownCode::isOneFence(const Fences& fences, std::string_view text) const {
    return !text.empty() && text.find_first_not_of(tree_[fences.id].fence) == std::string_view::npos;
}

std::optional<FormattedMarkdown> MarkdownCode::replaced(ByteRange range, std::string_view with) const {
    const std::optional<Fences> fences = fencesAt(offsetOf(range.start));
    if (!fences) {
        return std::nullopt;
    }
    const std::size_t start = offsetOf(range.start);
    const std::size_t end = offsetOf(range.end);
    if (start <= fences->infoEnd) {
        return replacedFence(*fences, start, end, with);
    }
    const std::string text = withPrefixes(*fences, with);
    if (!fences->isClosed || (end < fences->closing && start < fences->closing)) {
        return replacedCode(*fences, start, end, text);
    }
    if (start > fences->closing || end > fences->closing) {
        // More of the fence, or spaces after it, are still the fence.
        const bool isSpace = with.find_first_not_of(kSpaces) == std::string_view::npos;
        if (!isSpace && (!isOneFence(*fences, with) ||
                         start > fences->closing + static_cast<std::size_t>(tree_[fences->id].fenceLength))) {
            return std::nullopt;
        }
        const std::size_t cursor = start + with.size();
        FormattedMarkdown result = edited({{.range = range, .text = std::string(with)}}, cursor, cursor);
        return keepsFences(*fences, result) ? std::optional(std::move(result)) : std::nullopt;
    }
    // Right in front of the last fence, where what's typed is the last line of code.
    const std::string added = text.empty() ? "" : text + lineBreak_ + std::string(blankPrefix(fences->closing));
    const std::optional<FormattedMarkdown> result = replacedCode(*fences, start, end, added);
    if (!result) {
        return std::nullopt;
    }
    FormattedMarkdown moved = *result;
    const auto back = static_cast<std::int64_t>(added.size() - text.size());
    moved.selections.front().head = moved.selections.front().head + -back;
    moved.selections.front().anchor = moved.selections.front().head;
    return moved;
}

// A change to the first fence's line. More of its characters go in the last one too.
std::optional<FormattedMarkdown> MarkdownCode::replacedFence(const Fences& fences, std::size_t start, std::size_t end,
                                                             std::string_view with) const {
    if (start <= fences.opening || end > fences.infoEnd) {
        return std::nullopt;
    }
    const std::size_t cursor = start + with.size();
    const bool isGrowing = start == end && start <= fences.info && isOneFence(fences, with);
    if (!isGrowing && start < fences.info) {
        return std::nullopt;
    }
    std::string text(with);
    std::erase(text, '\r');
    std::ranges::replace(text, '\n', ' ');
    Changes changes{{.range = bytes(start, end), .text = std::move(text)}};
    if (isGrowing && fences.isClosed) {
        changes.push_back({.range = bytes(fences.closing, fences.closing), .text = std::string(with)});
    }
    FormattedMarkdown result = edited(std::move(changes), cursor, cursor);
    return keepsFences(fences, result) ? std::optional(std::move(result)) : std::nullopt;
}

std::optional<FormattedMarkdown> MarkdownCode::replacedCode(const Fences& fences, std::size_t start, std::size_t end,
                                                            const std::string& with) const {
    const std::size_t cursor = start + with.size();
    FormattedMarkdown plain = edited({{.range = bytes(start, end), .text = with}}, cursor, cursor);
    const Node& node = tree_[fences.id];
    const auto length = static_cast<std::size_t>(node.fenceLength);
    // Only these lines change, and it takes a fence in one of them to end the block.
    const std::string lines =
        std::string(slice(lineAt(start).start, start)) + with + std::string(slice(end, lineAt(end).end));
    const bool canEnd = lines.find(std::string(length, node.fence)) != std::string::npos;
    if (!fences.isClosed || !canEnd || keepsFences(fences, plain)) {
        return plain;
    }
    const std::string text = applied(text_, plain.changes);
    const Line line = lineAt(start);
    const std::size_t from = codeStart(fences, line);
    const std::optional<Line> below = lineAfter(line);
    const bool isFenceTyped = start == end && with == std::string(1, node.fence) && below && below->end == fences.end &&
                              start == line.end && slice(from, line.end) == std::string(length - 1, node.fence);
    if (isFenceTyped) {
        // What's typed to end the block is there already.
        const std::size_t above = lineBefore(line).value_or(line).end;
        const std::size_t after = fences.end - (line.end - above);
        return edited({{.range = bytes(above, line.end), .text = {}}}, after, after);
    }
    // Code that has a fence of its own needs longer ones around it.
    std::size_t longest = length;
    for (std::size_t place = text.find(node.fence, fences.infoEnd);
         place < text.size() - (text_.size() - fences.closing); place = text.find(node.fence, place)) {
        const std::size_t after = std::min(text.find_first_not_of(node.fence, place), text.size());
        longest = std::max(longest, after - place);
        place = after;
    }
    const std::string more(longest + 1 - length, node.fence);
    const std::size_t moved = cursor + more.size();
    FormattedMarkdown longer = edited({{.range = bytes(fences.info, fences.info), .text = more},
                                       {.range = bytes(start, end), .text = with},
                                       {.range = bytes(fences.closing, fences.closing), .text = more}},
                                      moved, moved);
    return keepsFences(fences, longer) ? std::optional(std::move(longer)) : std::nullopt;
}

std::string MarkdownCode::ending(std::string_view text, ByteOffset place, std::string_view typed,
                                 std::string_view lineBreak) {
    const ByteRange here{.start = place, .end = place};
    const std::vector<TextChange> changes{{.range = here, .text = std::string(typed)}};
    const std::string after = applied(text, changes);
    const MarkdownCode code(after, false, lineBreak);
    const std::optional<Fences> fences = code.fencesAt(offsetOf(place));
    if (!fences || fences->info != offsetOf(place) + typed.size() || fences->info != fences->infoEnd) {
        return {};
    }
    const auto hasOpenEnd = [](const std::vector<MarkdownShape>& shapes) {
        return std::ranges::any_of(shapes,
                                   [](const MarkdownShape& shape) { return !shape.isTable && !shape.isClosed; });
    };
    const std::vector<MarkdownShape> before = markdownShapes(text);
    std::vector<MarkdownShape> now = markdownShapes(after);
    const bool isOpen = hasOpenEnd(now) && !hasOpenEnd(before);
    std::erase_if(now, [&](const MarkdownShape& shape) { return shape.start == fences->opening; });
    const bool isTakingMore =
        !hasOpenEnd(before) &&
        !std::ranges::equal(
            before, now, [](const MarkdownShape& left, const MarkdownShape& right) { return left.saysTheSame(right); });
    if (!isOpen && !isTakingMore) {
        return {};
    }
    return std::string(lineBreak) + fences->prefix + after.substr(fences->opening, fences->info - fences->opening);
}

// MARK: Return

std::optional<FormattedMarkdown> MarkdownCode::nextLine(ByteRange range) const {
    const std::size_t start = offsetOf(range.start);
    const std::optional<Fences> fences = fencesAt(start);
    if (!fences) {
        return std::nullopt;
    }
    if (start < fences->info) {
        return withLineAbove(fences->opening);
    }
    if (fences->isClosed && start > fences->closing) {
        return withLineBelow(fences->end, fences->prefix);
    }
    const std::size_t end = offsetOf(range.end);
    if (fences->isClosed && end > fences->closing) {
        return std::nullopt;
    }
    const std::string added = lineBreak_ + fences->prefix;
    if (start <= fences->infoEnd) {
        if (end > fences->infoEnd) {
            return std::nullopt;
        }
        const std::size_t cursor = start + added.size();
        FormattedMarkdown result = edited({{.range = range, .text = added}}, cursor, cursor);
        return !fences->isClosed || keepsFences(*fences, result) ? std::optional(std::move(result)) : std::nullopt;
    }
    if (fences->isClosed && start == fences->closing) {
        const std::string line = lineBreak_ + blankPrefix(start);
        const std::size_t cursor = start + line.size();
        return edited({{.range = bytes(start, start), .text = line}}, cursor, cursor);
    }
    const Line line = lineAt(start);
    const std::size_t from = codeStart(*fences, line);
    const std::size_t text = std::min(text_.find_first_not_of(kSpaces, from), line.end);
    const std::string own(slice(line.start, from));
    const bool isWhole = own.size() >= fences->prefix.size();
    return replacedCode(*fences, start, end,
                        lineBreak_ + (isWhole ? blankPrefix(from) : fences->prefix) +
                            std::string(slice(from, std::clamp(start, from, text))));
}

std::optional<FormattedMarkdown> MarkdownCode::below(ByteOffset place) const {
    const std::optional<Fences> fences = fencesAt(offsetOf(place));
    if (!fences || !fences->isClosed || offsetOf(place) < fences->closing) {
        return std::nullopt;
    }
    const std::optional<Line> next = lineAfter(lineAt(fences->end));
    if (!next || text_.find_first_not_of(" \t\r\n", next->start) != std::string_view::npos) {
        return std::nullopt;
    }
    return edited({}, next->start, next->start);
}

// MARK: Backspace

std::optional<FormattedMarkdown> MarkdownCode::removedBackward(ByteOffset offset, int columns, bool& isPlain) const {
    const std::size_t place = offsetOf(offset);
    const std::optional<Fences> fences = fencesAt(place);
    isPlain = false;
    if (!fences || place <= fences->opening) {
        return std::nullopt;
    }
    const std::vector<Selection> here{Selection{.anchor = offset, .head = offset, .goalX = {}}};
    const auto withoutFences = [&] {
        auto found = MarkdownBlockFormat::formatted(text_, here, MarkdownFormat::CodeBlock, usesTabs_, lineBreak_);
        return found && isApartWithout(*fences, *found) ? std::move(found) : std::nullopt;
    };
    const auto going = [&](std::size_t target) { return edited({}, target, target); };
    if (place <= fences->infoEnd) {
        isPlain = place > fences->info;
        return isPlain ? std::nullopt : withoutFences();
    }
    const Line line = lineAt(place);
    const Line above = lineBefore(line).value_or(line);
    if (fences->isClosed && place >= fences->closing) {
        // Behind the fence there can be spaces.
        isPlain = place > fences->closing && slice(place - 1, place).find_first_of(kSpaces) == 0;
        return isPlain ? std::nullopt : std::optional(going(above.end));
    }
    if (const std::size_t from = codeStart(*fences, line); place > from) {
        const std::size_t spaces =
            slice(from, place).find_first_not_of(' ') == std::string_view::npos ? place - from : 0;
        isPlain = spaces == 0;
        const auto step = static_cast<std::size_t>(std::max(columns, 1));
        return isPlain ? std::nullopt : replacedCode(*fences, place - ((spaces - 1) % step) - 1, place, "");
    }
    const bool isFirst = above.end == fences->infoEnd;
    const std::string_view code = tree_[fences->id].content.text();
    if (isFirst && code.find_first_not_of("\r\n") == std::string_view::npos && std::ranges::count(code, '\n') <= 1) {
        return withoutFences();
    }
    if (isFirst && line.end > place) {
        return going(fences->infoEnd);
    }
    const std::size_t start = above.end;
    FormattedMarkdown joined = edited({{.range = bytes(start, place), .text = {}}}, start, start);
    return keepsFences(*fences, joined) ? std::optional(std::move(joined)) : replacedCode(*fences, start, place, "");
}

// MARK: Tab

std::optional<FormattedMarkdown> MarkdownCode::indented(ByteRange range, bool isOut, int columns) const {
    const std::size_t start = offsetOf(range.start);
    const std::size_t end = offsetOf(range.end);
    const std::optional<Fences> fences = fencesAt(start);
    if (!fences || start <= fences->infoEnd || (fences->isClosed && end >= fences->closing)) {
        return std::nullopt;
    }
    const std::string step = usesTabs_ ? "\t" : std::string(static_cast<std::size_t>(std::max(columns, 1)), ' ');
    if (!isOut && slice(start, end).find('\n') == std::string_view::npos) {
        const Line line = lineAt(start);
        const std::size_t from = codeStart(*fences, line);
        const std::size_t missing =
            usesTabs_ ? 1 : step.size() - (static_cast<std::size_t>(column(start) - column(from)) % step.size());
        return replacedCode(*fences, start, end, step.substr(0, missing));
    }
    std::vector<MarkdownEdit> edits;
    for (std::optional<Line> line = lineAt(start); line && line->start <= end; line = lineAfter(*line)) {
        const std::size_t from = codeStart(*fences, *line);
        const std::size_t text = std::min(text_.find_first_not_of(kSpaces, from), line->end);
        if (line->start == end && end > start) {
            break;
        }
        if (!isOut) {
            if (text < line->end) {
                edits.push_back({.start = from, .end = from, .text = step, .isClosing = false});
            }
            continue;
        }
        const std::size_t spaces = usesTabs_ ? kTab : step.size();
        const std::size_t most = slice(from, text).starts_with('\t') ? 1 : spaces;
        const std::size_t removed = std::min(most, text - from);
        if (removed > 0) {
            edits.push_back({.start = from, .end = from + removed, .text = {}, .isClosing = false});
        }
    }
    FormattedMarkdown result =
        formatted(std::move(edits), {Selection{.anchor = range.start, .head = range.end, .goalX = {}}});
    return !fences->isClosed || keepsFences(*fences, result) ? std::optional(std::move(result)) : std::nullopt;
}

} // namespace transom
