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

std::vector<MappedText> tableCells(const MappedText& line) {
    const std::string_view text = trimmed(line.text());
    std::vector<MappedText> cells;
    if (text.empty()) {
        return cells;
    }
    auto offset = static_cast<std::size_t>(text.data() - line.text().data());
    const std::size_t end = offset + text.size();
    offset += line.text()[offset] == '|' ? 1 : 0;

    MappedText cell;
    std::size_t start = offset;
    const auto take = [&](std::size_t until) {
        for (const MappedText::Piece& piece : line.pieces(start, until)) {
            cell.append(piece);
        }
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
            take(offset);
            cells.push_back(trimmedCell(cell));
            cell = {};
            start = offset + 1;
            isEnded = start >= end;
        }
    }
    if (!isEnded) {
        take(end);
        cells.push_back(trimmedCell(cell));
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
    for (const MappedText& cell : tableCells(text)) {
        const std::string_view mark = cell.text();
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
