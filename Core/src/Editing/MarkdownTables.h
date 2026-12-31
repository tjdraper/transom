#pragma once

#include "MarkdownEdits.h"
#include "MarkdownText.h"
#include "TransomCore/Positions.h"

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

enum class CellStep : std::uint8_t { Next, Previous, Below };

// The tables of a Markdown file, and what typing, Tab, Return, and Backspace do in a cell. Every change is read again
// before it's used, and never makes a table another number of rows or columns, or changes what another cell says.
class MarkdownTables : public MarkdownText {
public:
    MarkdownTables(std::string_view text, bool usesTabs, std::string_view lineBreak)
        : MarkdownText(text, usesTabs, lineBreak) {}

    [[nodiscard]] bool hasCellAt(ByteOffset place) const { return cellAt(offsetOf(place)).has_value(); }
    // Text in place of some of a cell's, with what would end the cell written another way. Nothing when it can't be
    // done without breaking the table.
    [[nodiscard]] std::optional<FormattedMarkdown> replaced(ByteRange range, std::string_view with) const;
    // Goes to another cell, and adds a row after the last one. Nothing when there's no cell to go to.
    [[nodiscard]] std::optional<FormattedMarkdown> stepped(ByteOffset from, CellStep step) const;
    // What Backspace does, where `previous` is the start of the character before the cursor. At the start of a row
    // without text, it takes the row away. Nothing at the start of any other cell.
    [[nodiscard]] std::optional<FormattedMarkdown> removedBackward(ByteOffset place, ByteOffset previous) const;
    // A line below a table that's the last thing in the file.
    [[nodiscard]] std::optional<FormattedMarkdown> leaving(ByteOffset place) const;
    // One above it, from the start of its first cell, when there's no text to go to there.
    [[nodiscard]] std::optional<FormattedMarkdown> leavingAbove(ByteOffset place) const;
    // A table whose first row is the line that ends at a place, such as `| a | b |`.
    [[nodiscard]] std::optional<FormattedMarkdown> started(ByteOffset place) const;

private:
    // What's between two of a row's `|`, spaces included.
    struct Span {
        std::size_t start = 0;
        std::size_t end = 0;
    };
    struct Cell {
        NodeId table = markdown::kNoNode;
        NodeId row = markdown::kNoNode;
        std::size_t rowIndex = 0;
        std::size_t index = 0;
        std::vector<Span> spans;
        // Whether the row ends before the cell does. Its place is then the end of the row.
        [[nodiscard]] bool isMissing() const { return index >= spans.size(); }
    };
    struct Borders {
        bool atStart = false;
        bool atEnd = false;
    };

    [[nodiscard]] std::optional<Cell> cellAt(std::size_t place) const;
    // Without the spaces around it.
    [[nodiscard]] Span rowText(const Node& row) const;
    [[nodiscard]] std::vector<Span> spansIn(Span row) const;
    [[nodiscard]] Span textOf(Span cell) const;
    [[nodiscard]] Borders bordersOf(Span row) const;
    [[nodiscard]] Span withWholeEscapes(Span range, Span cell) const;
    [[nodiscard]] std::string escaped(std::string_view text, Span range, Span cell) const;
    [[nodiscard]] FormattedMarkdown withCells(const Cell& cell, std::size_t index, std::string_view text) const;
    [[nodiscard]] FormattedMarkdown selecting(Span cell) const;
    [[nodiscard]] std::optional<FormattedMarkdown> withoutEmptyRow(const Cell& cell) const;
    [[nodiscard]] FormattedMarkdown withRow(const Cell& last) const;
    [[nodiscard]] std::vector<std::string> emptyCells(const Cell& last) const;
    [[nodiscard]] std::vector<Span> linesOf(NodeId table) const;
    // Whether every other cell of a table, and everything else, says the same after a change.
    [[nodiscard]] bool keepsTheRest(const FormattedMarkdown& change, const Cell& cell, std::ptrdiff_t rowsAdded) const;
};

} // namespace transom
