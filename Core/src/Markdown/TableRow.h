#pragma once

#include "Tree.h"

#include <string_view>
#include <vector>

namespace transom::markdown {

// The columns of a table, from the line below its header. Empty for any other line.
std::vector<CellAlignment> tableColumns(std::string_view line);

struct CellText {
    MappedText text;
    // Where the text goes in one that has none.
    ByteOffset place;
};
std::vector<CellText> tableCells(const MappedText& line);

} // namespace transom::markdown
