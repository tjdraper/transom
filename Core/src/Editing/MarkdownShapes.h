#pragma once

#include "TransomCore/Document.h"

#include <cstddef>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

// What a table or a block of code says, to compare with what it says after an edit.
struct MarkdownShape {
    bool isTable = false;
    // Where it is in the file.
    std::size_t start = 0;
    std::size_t end = 0;
    // From the first of its text to the last, without the `|` or fences around it.
    std::size_t textStart = 0;
    std::size_t textEnd = 0;
    // A table's cells. A block of code has its language and its text in one row.
    std::vector<std::vector<std::string>> rows;
    // Whether a block of code has the fence that ends it.
    bool isClosed = false;

    [[nodiscard]] bool saysTheSame(const MarkdownShape& other) const {
        return isTable == other.isTable && rows == other.rows && isClosed == other.isClosed;
    }
};

// Those with a header and cells, and those with fences, in the order they're in the file.
std::vector<MarkdownShape> markdownShapes(std::string_view text);

// A range that has all the text of one of them, and more than that, takes its `|` or fences along.
ByteRange withWholeShapes(std::string_view text, ByteRange range);

// Whether a table or a block of code ends there.
bool endsShape(std::string_view text, ByteOffset place);

// Whether every table has as many cells after some changes as before, whatever those say. It only matters with a
// selection in one.
bool keepsCells(std::string_view text, const std::vector<Selection>& selections,
                const std::vector<TextChange>& changes);

// Whether some changes leave every table and every block of code as it is, apart from those they remove all of.
bool keepsShapes(std::string_view text, const std::vector<TextChange>& changes);

} // namespace transom
