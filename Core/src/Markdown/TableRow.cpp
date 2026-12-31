#include "TableRow.h"

#include "Letters.h"

#include <algorithm>
#include <utility>

namespace transom::markdown {

namespace {

// Such as `:--:`.
bool isColumn(std::string_view cell) {
    if (cell.starts_with(':')) {
        cell.remove_prefix(1);
    }
    if (cell.ends_with(':')) {
        cell.remove_suffix(1);
    }
    return !cell.empty() && cell.find_first_not_of('-') == std::string_view::npos;
}

// The part of a cell without the spaces around it.
MappedText trimmedCell(const MappedText& cell) {
    const std::string_view text = trimmed(cell.text());
    if (text.empty()) {
        return {};
    }
    const auto start = static_cast<std::size_t>(text.data() - cell.text().data());
    return cell.slice(start, start + text.size());
}

} // namespace

std::vector<CellText> tableCells(const MappedText& line) {
    const std::string_view text = trimmed(line.text());
    std::vector<CellText> cells;
    if (text.empty()) {
        return cells;
    }
    auto offset = static_cast<std::size_t>(text.data() - line.text().data());
    const std::size_t end = offset + text.size();
    offset += line.text()[offset] == '|' ? 1 : 0;

    MappedText cell;
    std::size_t start = offset;
    std::size_t cellStart = offset;
    const auto take = [&](std::size_t until) {
        for (const MappedText::Piece& piece : line.pieces(start, until)) {
            cell.append(piece);
        }
    };
    const auto finish = [&](std::size_t until) {
        take(until);
        // After the space that's usually there.
        const std::size_t place = std::min(cellStart + 1, until);
        cells.push_back({.text = trimmedCell(cell), .place = line.source(place, place).start});
        cell = {};
    };
    bool isEnded = offset >= end;
    for (; offset < end; ++offset) {
        const char character = line.text()[offset];
        if (character == '\\' && offset + 1 < end) {
            if (line.text()[offset + 1] == '|') {
                take(offset);
                start = offset + 1;
            }
            ++offset;
        } else if (character == '|') {
            finish(offset);
            start = offset + 1;
            cellStart = start;
            isEnded = start >= end;
        }
    }
    if (!isEnded) {
        finish(end);
    }
    return cells;
}

std::vector<CellAlignment> tableColumns(std::string_view line) {
    if (line.find_first_not_of("|:- \t\v\f") != std::string_view::npos || line.find('-') == std::string_view::npos) {
        return {};
    }
    MappedText text;
    text.append(line, 0);
    std::vector<CellAlignment> columns;
    for (const CellText& cell : tableCells(text)) {
        const std::string_view mark = cell.text.text();
        if (!isColumn(mark)) {
            return {};
        }
        const bool isLeft = mark.starts_with(':');
        const bool isRight = mark.ends_with(':');
        if (isLeft && isRight) {
            columns.push_back(CellAlignment::Center);
        } else if (isRight) {
            columns.push_back(CellAlignment::Right);
        } else {
            columns.push_back(isLeft ? CellAlignment::Left : CellAlignment::None);
        }
    }
    return columns;
}

} // namespace transom::markdown
