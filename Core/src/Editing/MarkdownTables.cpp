#include "MarkdownTables.h"

#include "../Markdown/BlockReader.h"
#include "../Markdown/Letters.h"
#include "MarkdownShapes.h"
#include "TransomCore/Characters.h"

#include <algorithm>
#include <iterator>
#include <utility>

namespace transom {

using markdown::kNoNode;

namespace {

// Whether a `\` at the end of a cell's text would escape what comes next.
bool endsEscaping(std::string_view text) {
    return (text.size() - (text.find_last_not_of('\\') + 1)) % 2 == 1;
}

std::string onOneLine(std::string_view text) {
    std::string line;
    for (std::size_t start = 0; start < text.size();) {
        const std::size_t end = std::min(text.find_first_of("\r\n", start), text.size());
        if (end > start) {
            line += line.empty() ? "" : " ";
            line += text.substr(start, end - start);
        }
        start = end + 1;
    }
    return line;
}

std::size_t widthOf(std::string_view text, bool isWithWide) {
    std::size_t width = 0;
    while (!text.empty()) {
        const DecodedCharacter found = decodeUtf8(text.data(), static_cast<std::int64_t>(text.size()));
        width += isWithWide && isWide(found.character) ? 2 : 1;
        text.remove_prefix(static_cast<std::size_t>(std::max(found.bytes, 1)));
    }
    return width;
}

} // namespace

// MARK: Finding a cell

MarkdownTables::Span MarkdownTables::rowText(const Node& row) const {
    const std::string_view text = markdown::trimmed(slice(startOf(row), endOf(row)));
    const auto start = static_cast<std::size_t>(text.data() - text_.data());
    return {.start = start, .end = start + text.size()};
}

MarkdownTables::Borders MarkdownTables::bordersOf(Span row) const {
    const std::string_view text = slice(row.start, row.end);
    return {.atStart = text.starts_with('|'),
            .atEnd = text.size() > 1 && text.ends_with('|') && !endsEscaping(text.substr(0, text.size() - 1))};
}

// The same cells that the reader finds.
std::vector<MarkdownTables::Span> MarkdownTables::spansIn(Span row) const {
    std::vector<Span> cells;
    std::size_t start = row.start + (bordersOf(row).atStart ? 1 : 0);
    for (std::size_t place = start; place < row.end; ++place) {
        if (text_[place] == '\\') {
            ++place;
        } else if (text_[place] == '|') {
            cells.push_back({.start = start, .end = place});
            start = place + 1;
        }
    }
    if (start < row.end) {
        cells.push_back({.start = start, .end = row.end});
    }
    return cells;
}

MarkdownTables::Span MarkdownTables::textOf(Span cell) const {
    const std::string_view text = markdown::trimmed(slice(cell.start, cell.end));
    if (text.empty()) {
        // After the space that's usually there, as the reader has it.
        const std::size_t place = std::min(cell.start + 1, cell.end);
        return {.start = place, .end = place};
    }
    const auto start = static_cast<std::size_t>(text.data() - text_.data());
    return {.start = start, .end = start + text.size()};
}

std::optional<MarkdownTables::Cell> MarkdownTables::cellAt(std::size_t place) const {
    std::optional<Cell> found;
    visitAll([&](NodeId id) {
        const Node& table = tree_[id];
        if (table.kind != NodeKind::Table || startOf(table) > place || lineAt(endOf(table)).end < place) {
            return;
        }
        std::size_t rowIndex = 0;
        for (NodeId row = table.firstChild; row != kNoNode; row = tree_[row].next, ++rowIndex) {
            if (startOf(tree_[row]) > place || lineAt(startOf(tree_[row])).end < place) {
                continue;
            }
            const Span text = rowText(tree_[row]);
            Cell cell{.table = id, .row = row, .rowIndex = rowIndex, .index = 0, .spans = spansIn(text)};
            if (!bordersOf(text).atEnd && !cell.spans.empty()) {
                // Nothing ends it before the line does.
                cell.spans.back().end = lineAt(text.start).end;
            }
            while (cell.index < cell.spans.size() && cell.spans[cell.index].end < place) {
                ++cell.index;
            }
            const bool isPastLast = cell.index == cell.spans.size() || cell.index >= table.columns.size();
            if (isPastLast && cell.spans.size() >= table.columns.size()) {
                cell.index = table.columns.size() - 1;
            }
            found = std::move(cell);
        }
    });
    return found;
}

// MARK: Typing

// A `\|` or `\\` is one character, and half of one would change where the cell ends.
MarkdownTables::Span MarkdownTables::withWholeEscapes(Span range, Span cell) const {
    const bool isInserting = range.start == range.end;
    for (std::size_t place = cell.start; place + 1 < cell.end; ++place) {
        if (text_[place] != '\\') {
            continue;
        }
        const std::size_t second = place + 1;
        if (text_[second] == '\\' || text_[second] == '|') {
            range.start = range.start == second ? place : range.start;
            const std::size_t end = isInserting ? place : second + 1;
            range.end = range.end == second ? end : range.end;
        }
        place = second;
    }
    return range;
}

std::string MarkdownTables::escaped(std::string_view text, Span range, Span cell) const {
    std::string before(slice(cell.start, range.start));
    const std::size_t from = before.size();
    for (const char character : text) {
        if (character == '|' && !endsEscaping(before)) {
            before += '\\';
        }
        before += character;
    }
    const char next = range.end < text_.size() ? text_[range.end] : '\0';
    if (endsEscaping(before) && (next == '|' || next == '\\')) {
        before += '\\';
    }
    return before.substr(from);
}

bool MarkdownTables::keepsTheRest(const FormattedMarkdown& change, const Cell& cell, std::ptrdiff_t rowsAdded) const {
    std::vector<MarkdownShape> before = markdownShapes(text_);
    std::vector<MarkdownShape> after = markdownShapes(applied(text_, change.changes));
    const auto table = std::ranges::find_if(before, [&](const MarkdownShape& shape) {
        return shape.isTable && shape.start <= startOf(tree_[cell.row]) && shape.end >= startOf(tree_[cell.row]);
    });
    if (table == before.end() || after.size() != before.size()) {
        return false;
    }
    MarkdownShape& changed = after[static_cast<std::size_t>(table - before.begin())];
    if (std::ssize(changed.rows) != std::ssize(table->rows) + rowsAdded) {
        return false;
    }
    const auto row = static_cast<std::ptrdiff_t>(cell.rowIndex);
    if (rowsAdded > 0) {
        changed.rows.erase(changed.rows.begin() + row + 1);
    } else if (rowsAdded < 0) {
        table->rows.erase(table->rows.begin() + row);
    } else if (cell.index < changed.rows[cell.rowIndex].size()) {
        changed.rows[cell.rowIndex][cell.index] = table->rows[cell.rowIndex][cell.index];
    }
    return std::ranges::equal(
        before, after, [](const MarkdownShape& left, const MarkdownShape& right) { return left.saysTheSame(right); });
}

std::optional<FormattedMarkdown> MarkdownTables::replaced(ByteRange range, std::string_view with) const {
    const std::optional<Cell> cell = cellAt(offsetOf(range.start));
    if (!cell) {
        return std::nullopt;
    }
    const std::string line = onOneLine(with);
    if (cell->isMissing()) {
        FormattedMarkdown added = withCells(*cell, cell->spans.size(), escaped(line, {}, {}));
        return keepsTheRest(added, *cell, 0) ? std::optional(std::move(added)) : std::nullopt;
    }
    const Span span = cell->spans[cell->index];
    // From after the last `|` too, where the cursor can't be seen to be anywhere else.
    const std::size_t start = std::clamp(offsetOf(range.start), span.start, span.end);
    if (offsetOf(range.end) > std::max(span.end, start)) {
        return std::nullopt;
    }
    const Span whole = withWholeEscapes({.start = start, .end = std::max(offsetOf(range.end), start)}, span);
    const std::string text = escaped(line, whole, span);
    const Span row = rowText(tree_[cell->row]);
    const Borders borders = bordersOf(row);
    // A row without a `|` at its start or end can need one once a cell there is empty, or starts as a list would.
    for (const Borders added :
         {Borders{}, Borders{.atStart = true}, Borders{.atEnd = true}, Borders{.atStart = true, .atEnd = true}}) {
        if ((added.atStart && borders.atStart) || (added.atEnd && borders.atEnd)) {
            continue;
        }
        Changes changes;
        const std::string_view first = added.atStart ? "| " : "";
        if (added.atStart) {
            changes.push_back({.range = bytes(row.start, row.start), .text = std::string(first)});
        }
        changes.push_back({.range = bytes(whole.start, whole.end), .text = text});
        if (added.atEnd) {
            const std::size_t end = std::max(row.end, whole.end);
            changes.push_back({.range = bytes(end, end), .text = " |"});
        }
        const std::size_t cursor = first.size() + whole.start + text.size();
        FormattedMarkdown result = edited(std::move(changes), cursor, cursor);
        // Between a `|` at both ends of the row, nothing can be read another way, and reading it all again takes time.
        if ((borders.atStart && borders.atEnd) || keepsTheRest(result, *cell, 0)) {
            return result;
        }
    }
    return std::nullopt;
}

// Writes the cells that a row leaves out, up to one that gets some text.
FormattedMarkdown MarkdownTables::withCells(const Cell& cell, std::size_t index, std::string_view text) const {
    const Span row = rowText(tree_[cell.row]);
    const std::string_view written = slice(row.start, row.end);
    const bool isTight =
        written.size() > 1 && written.starts_with('|') && kSpaces.find(written[1]) == std::string::npos;
    const std::string_view space = isTight ? "" : " ";
    std::string added = bordersOf(row).atEnd ? "" : std::string(space) + "|";
    for (std::size_t next = cell.spans.size(); next < index; ++next) {
        added += std::string(space) + std::string(space) + "|";
    }
    added += space;
    const std::size_t start = row.end + added.size();
    added += text;
    added += std::string(space) + "|";
    const std::size_t cursor = start + text.size();
    return edited({{.range = bytes(row.end, row.end), .text = std::move(added)}}, cursor, cursor);
}

// MARK: Going from one cell to another

FormattedMarkdown MarkdownTables::selecting(Span cell) const {
    const Span text = textOf(cell);
    return edited({}, text.start, text.end);
}

std::optional<FormattedMarkdown> MarkdownTables::stepped(ByteOffset from, CellStep step) const {
    std::optional<Cell> cell = cellAt(offsetOf(from));
    if (!cell) {
        return std::nullopt;
    }
    const std::size_t columns = tree_[cell->table].columns.size();
    const NodeId below = tree_[cell->row].next;
    if (step == CellStep::Previous) {
        if (cell->index > 0) {
            return selecting(cell->spans[std::min(cell->index, cell->spans.size()) - 1]);
        }
        const NodeId above = tree_[cell->row].previous;
        const std::vector<Span> spans = above == kNoNode ? std::vector<Span>{} : spansIn(rowText(tree_[above]));
        return spans.empty() ? std::nullopt : std::optional(selecting(spans[std::min(columns, spans.size()) - 1]));
    }
    const bool isInRow = step == CellStep::Next && cell->index + 1 < columns;
    const std::size_t next = isInRow ? cell->index + 1 : 0;
    const std::size_t index = step == CellStep::Below ? cell->index : next;
    if (!isInRow) {
        if (below == kNoNode) {
            return step == CellStep::Next ? std::optional(withRow(*cell)) : std::nullopt;
        }
        cell->row = below;
        ++cell->rowIndex;
        cell->spans = spansIn(rowText(tree_[below]));
    }
    cell->index = index;
    if (cell->isMissing()) {
        FormattedMarkdown added = withCells(*cell, index, "");
        return keepsTheRest(added, *cell, 0) ? std::optional(std::move(added)) : std::nullopt;
    }
    FormattedMarkdown found = selecting(cell->spans[index]);
    if (step == CellStep::Below) {
        found.selections.front().anchor = found.selections.front().head;
    }
    return found;
}

// Every line of a table, the one below its header included.
std::vector<MarkdownTables::Span> MarkdownTables::linesOf(NodeId table) const {
    std::vector<Span> lines;
    for (NodeId row = tree_[table].firstChild; row != kNoNode; row = tree_[row].next) {
        lines.push_back(rowText(tree_[row]));
        if (lines.size() > 1) {
            continue;
        }
        if (const std::optional<Line> below = lineAfter(lineAt(lines.front().start))) {
            Node line;
            line.source = bytes(std::min(inside(*below, tree_[table].parent).end, below->end), below->end);
            lines.push_back(rowText(line));
        }
    }
    return lines;
}

// As wide as the others when those line up, and otherwise only the spaces that go around text.
std::vector<std::string> MarkdownTables::emptyCells(const Cell& last) const {
    const std::size_t columns = tree_[last.table].columns.size();
    const std::vector<Span> lines = linesOf(last.table);
    const std::vector<Span> header = spansIn(lines.front());
    const std::vector<Span>& spans = last.spans.size() == columns ? last.spans : header;
    const auto isSpace = [&](std::size_t place) { return kSpaces.find(text_[place]) != std::string_view::npos; };
    const bool isTight =
        std::ranges::none_of(spans, [&](const Span& span) { return span.start < span.end && isSpace(span.start); });
    if (isTight) {
        return std::vector<std::string>(columns);
    }
    for (const bool isWithWide : {true, false}) {
        const auto widthsOf = [&](const Span& line) {
            std::vector<std::size_t> widths;
            for (const Span& span : spansIn(line)) {
                widths.push_back(widthOf(slice(span.start, span.end), isWithWide));
            }
            return widths;
        };
        const std::vector<std::size_t> widths = widthsOf(lines.front());
        const bool isLinedUp = std::ranges::all_of(lines, [&](const Span& line) {
            const Borders borders = bordersOf(line);
            return borders.atStart && borders.atEnd && widthsOf(line) == widths;
        });
        if (isLinedUp) {
            std::vector<std::string> cells;
            // One that's only wide enough for a letter is that with the letter in it.
            std::ranges::transform(widths, std::back_inserter(cells),
                                   [](std::size_t width) { return std::string(width > 3 ? width : 2, ' '); });
            return cells;
        }
    }
    const bool isSpacedAtEnd = std::ranges::any_of(spans, [&](const Span& span) {
        const Span text = textOf(span);
        return text.start < text.end && text.end < span.end;
    });
    return std::vector<std::string>(columns, isSpacedAtEnd ? "  " : " ");
}

FormattedMarkdown MarkdownTables::withRow(const Cell& last) const {
    const std::vector<Span> lines = linesOf(last.table);
    // The first line can have an item's bullet in front of it, and the one below the header never does.
    const Span like = lines[std::min(last.rowIndex + 1, lines.size() - 1)];
    const Line line = lineAt(rowText(tree_[last.row]).start);
    const Line end = last.rowIndex == 0 ? lineAt(like.start) : line;
    const std::vector<std::string> cells = emptyCells(last);
    std::string added = lineBreak_ + std::string(slice(lineAt(like.start).start, like.start)) + "|";
    const std::size_t place = end.end + added.size() + std::min<std::size_t>(cells.front().size(), 1);
    for (const std::string& cell : cells) {
        added += cell + "|";
    }
    return edited({{.range = bytes(end.end, end.end), .text = std::move(added)}}, place, place);
}

std::optional<FormattedMarkdown> MarkdownTables::removedBackward(ByteOffset place, ByteOffset previous) const {
    const std::optional<Cell> cell = cellAt(offsetOf(place));
    if (!cell || cell->isMissing()) {
        return std::nullopt;
    }
    if (offsetOf(place) <= textOf(cell->spans[cell->index]).start) {
        return withoutEmptyRow(*cell);
    }
    return replaced({.start = previous, .end = place}, "");
}

std::optional<FormattedMarkdown> MarkdownTables::withoutEmptyRow(const Cell& cell) const {
    const auto hasText = [&](const Span& span) { return textOf(span).start < textOf(span).end; };
    if (cell.index > 0 || cell.rowIndex == 0 || std::ranges::any_of(cell.spans, hasText)) {
        return std::nullopt;
    }
    const Line line = lineAt(startOf(tree_[cell.row]));
    const Line above = lineBefore(line).value_or(line);
    const std::vector<Span> spans = spansIn(rowText(tree_[tree_[cell.row].previous]));
    const std::size_t cursor = textOf(spans[std::min(tree_[cell.table].columns.size(), spans.size()) - 1]).end;
    FormattedMarkdown removed = edited({{.range = bytes(above.end, line.end), .text = {}}}, cursor, cursor);
    return keepsTheRest(removed, cell, -1) ? std::optional(std::move(removed)) : std::nullopt;
}

// MARK: Outside of a table

std::optional<FormattedMarkdown> MarkdownTables::leavingAbove(ByteOffset place) const {
    const std::optional<Cell> cell = cellAt(offsetOf(place));
    if (!cell || cell->isMissing() || cell->rowIndex > 0 || cell->index > 0 ||
        offsetOf(place) > textOf(cell->spans.front()).start || isBelowText(cell->table)) {
        return std::nullopt;
    }
    return withLineAbove(rowText(tree_[cell->row]).start);
}

std::optional<FormattedMarkdown> MarkdownTables::leaving(ByteOffset place) const {
    const std::optional<Cell> cell = cellAt(offsetOf(place));
    if (!cell || tree_[cell->row].next != kNoNode) {
        return std::nullopt;
    }
    const Line last = lineAt(endOf(tree_[cell->table]));
    if (text_.find_first_not_of(" \t\r\n>", last.end) != std::string_view::npos) {
        return std::nullopt;
    }
    const Span like = linesOf(cell->table).back();
    return withLineBelow(last.end, std::string(slice(lineAt(like.start).start, like.start)));
}

std::optional<FormattedMarkdown> MarkdownTables::started(ByteOffset place) const {
    const Line line = lineAt(offsetOf(place));
    const Node* paragraph = nullptr;
    visitAll([&](NodeId id) {
        const Node& node = tree_[id];
        if (node.kind == NodeKind::Paragraph && startOf(node) >= line.start && startOf(node) <= line.end) {
            paragraph = &node;
        }
    });
    if (paragraph == nullptr || offsetOf(place) != line.end || endOf(*paragraph) > line.end) {
        return std::nullopt;
    }
    Node source;
    source.source = bytes(startOf(*paragraph), line.end);
    const Span row = rowText(source);
    const Borders borders = bordersOf(row);
    const std::vector<Span> spans = spansIn(row);
    if (!borders.atStart || !borders.atEnd ||
        std::ranges::all_of(spans, [&](const Span& span) { return textOf(span).start == textOf(span).end; })) {
        return std::nullopt;
    }
    const std::string prefix = blankPrefix(row.start);
    std::string rule = lineBreak_ + prefix + "|";
    std::string cells = lineBreak_ + prefix + "|";
    const bool isTight = std::ranges::all_of(spans, [&](const Span& span) { return textOf(span).start == span.start; });
    for (const Span& span : spans) {
        const std::size_t width = widthOf(slice(span.start, span.end), true);
        const std::string_view space = isTight ? "" : " ";
        const std::size_t dashes = std::max<std::size_t>(width - std::min(width, 2 * space.size()), 3);
        rule += std::string(space) + std::string(dashes, '-') + std::string(space) + "|";
        cells += isTight ? "|" : "  |";
    }
    const std::size_t cursor = line.end + rule.size() + lineBreak_.size() + prefix.size() + 1 + (isTight ? 0 : 1);
    FormattedMarkdown result = edited({{.range = bytes(line.end, line.end), .text = rule + cells}}, cursor, cursor);
    const auto after = markdownShapes(applied(text_, result.changes));
    const bool isTable = std::ranges::any_of(after, [&](const MarkdownShape& shape) {
        return shape.isTable && shape.start >= line.start && shape.start <= line.end && shape.rows.size() == 2;
    });
    return isTable ? std::optional(std::move(result)) : std::nullopt;
}

} // namespace transom
