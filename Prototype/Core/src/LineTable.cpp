#include "TransomCore/LineTable.h"

#include <algorithm>

namespace transom {

namespace {
constexpr std::size_t kBlockLines = 512;
}

LineTable::LineTable() {
    reset({LineInfo{}});
}

void LineTable::Block::summarize() {
    rows = 0;
    longest = 0;
    for (const LineInfo& line : lines) {
        rows += line.visibleRows();
        longest = std::max(longest, line.length);
    }
}

void LineTable::reset(std::vector<LineInfo> lines) {
    blocks_.clear();
    blocks_.reserve(lines.size() / kBlockLines + 1);
    for (std::size_t start = 0; start < lines.size(); start += kBlockLines) {
        const std::size_t end = std::min(start + kBlockLines, lines.size());
        Block block;
        block.lines.assign(lines.begin() + static_cast<std::ptrdiff_t>(start),
                           lines.begin() + static_cast<std::ptrdiff_t>(end));
        block.summarize();
        blocks_.push_back(std::move(block));
    }
    invalidateTotals(0);
}

void LineTable::refreshTotals() const {
    if (validTotals_ == blocks_.size() + 1) {
        return;
    }
    totals_.resize(blocks_.size() + 1);
    totals_[0] = {};
    for (std::size_t index = std::max<std::size_t>(validTotals_, 1); index <= blocks_.size(); ++index) {
        const Block& block = blocks_[index - 1];
        totals_[index] = {.lines = totals_[index - 1].lines + static_cast<std::int64_t>(block.lines.size()),
                          .rows = totals_[index - 1].rows + block.rows};
    }
    validTotals_ = blocks_.size() + 1;
}

void LineTable::invalidateTotals(std::size_t block) {
    validTotals_ = std::min(validTotals_, block + 1);
}

std::size_t LineTable::blockHolding(LineIndex line) const {
    refreshTotals();
    const auto found = std::upper_bound(totals_.begin(), totals_.end(), line.value,
                                        [](std::int64_t value, const Totals& totals) { return value < totals.lines; });
    const auto index = static_cast<std::size_t>(std::distance(totals_.begin(), found));
    return std::clamp<std::size_t>(index, 1, blocks_.size()) - 1;
}

LineInfo LineTable::at(LineIndex line) const {
    const std::size_t block = blockHolding(line);
    return blocks_[block].lines[static_cast<std::size_t>(line.value - totals_[block].lines)];
}

void LineTable::update(LineIndex line, const LineInfo& info) {
    const std::size_t index = blockHolding(line);
    Block& block = blocks_[index];
    LineInfo& existing = block.lines[static_cast<std::size_t>(line.value - totals_[index].lines)];
    const std::int64_t rowChange = info.visibleRows() - existing.visibleRows();
    const bool mayShrink = existing.length == block.longest && info.length < existing.length;
    existing = info;
    if (mayShrink) {
        block.summarize();
    } else {
        block.rows += rowChange;
        block.longest = std::max(block.longest, info.length);
    }
    if (rowChange != 0) {
        invalidateTotals(index);
    }
}

void LineTable::replace(LineIndex first, std::int64_t count, std::span<const LineInfo> replacement) {
    if (count == 1 && replacement.size() == 1) {
        update(first, replacement.front());
        return;
    }
    const std::size_t firstBlock = blockHolding(first);
    const std::size_t lastBlock = count > 0 ? blockHolding(first + (count - 1)) : firstBlock;
    const auto offset = static_cast<std::ptrdiff_t>(first.value - totals_[firstBlock].lines);
    const auto tailOffset = static_cast<std::ptrdiff_t>(first.value + count - totals_[lastBlock].lines);

    std::vector<LineInfo> merged(blocks_[firstBlock].lines.begin(), blocks_[firstBlock].lines.begin() + offset);
    merged.insert(merged.end(), replacement.begin(), replacement.end());
    merged.insert(merged.end(), blocks_[lastBlock].lines.begin() + tailOffset, blocks_[lastBlock].lines.end());

    std::vector<Block> rebuilt;
    const std::size_t pieces = merged.size() <= 2 * kBlockLines ? 1 : merged.size() / kBlockLines;
    for (std::size_t piece = 0; piece < pieces; ++piece) {
        Block block;
        block.lines.assign(merged.begin() + static_cast<std::ptrdiff_t>(merged.size() * piece / pieces),
                           merged.begin() + static_cast<std::ptrdiff_t>(merged.size() * (piece + 1) / pieces));
        block.summarize();
        if (!block.lines.empty() || blocks_.size() == lastBlock - firstBlock + 1) {
            rebuilt.push_back(std::move(block));
        }
    }
    const auto position = blocks_.begin() + static_cast<std::ptrdiff_t>(firstBlock);
    if (firstBlock == lastBlock && rebuilt.size() == 1) {
        *position = std::move(rebuilt.front());
    } else {
        const auto after = blocks_.erase(position, blocks_.begin() + static_cast<std::ptrdiff_t>(lastBlock) + 1);
        blocks_.insert(after, std::make_move_iterator(rebuilt.begin()), std::make_move_iterator(rebuilt.end()));
    }
    invalidateTotals(firstBlock);
}

void LineTable::setHidden(LineIndex first, LineIndex end, bool isHidden) {
    if (first >= end) {
        return;
    }
    const std::size_t firstBlock = blockHolding(first);
    for (std::size_t index = firstBlock; index < blocks_.size() && totals_[index].lines < end.value; ++index) {
        Block& block = blocks_[index];
        const auto size = static_cast<std::int64_t>(block.lines.size());
        const std::int64_t from = std::max<std::int64_t>(first.value - totals_[index].lines, 0);
        const std::int64_t until = std::min<std::int64_t>(end.value - totals_[index].lines, size);
        for (std::int64_t line = from; line < until; ++line) {
            block.lines[static_cast<std::size_t>(line)].isHidden = isHidden;
        }
        block.summarize();
    }
    invalidateTotals(firstBlock);
}

void LineTable::transform(const std::function<void(LineInfo&)>& change) {
    for (Block& block : blocks_) {
        for (LineInfo& line : block.lines) {
            change(line);
        }
        block.summarize();
    }
    invalidateTotals(0);
}

std::int64_t LineTable::lineCount() const {
    refreshTotals();
    return totals_.back().lines;
}

std::int64_t LineTable::rowCount() const {
    refreshTotals();
    return totals_.back().rows;
}

std::int64_t LineTable::longestLine() const {
    std::uint32_t longest = 0;
    for (const Block& block : blocks_) {
        longest = std::max(longest, block.longest);
    }
    return longest;
}

std::int64_t LineTable::firstRow(LineIndex line) const {
    const std::size_t index = blockHolding(line);
    std::int64_t row = totals_[index].rows;
    const std::int64_t offset =
        std::min(line.value - totals_[index].lines, static_cast<std::int64_t>(blocks_[index].lines.size()));
    for (std::int64_t position = 0; position < offset; ++position) {
        row += blocks_[index].lines[static_cast<std::size_t>(position)].visibleRows();
    }
    return row;
}

LineTable::Location LineTable::locate(std::int64_t row) const {
    refreshTotals();
    row = std::clamp<std::int64_t>(row, 0, std::max<std::int64_t>(rowCount() - 1, 0));
    const auto found = std::upper_bound(totals_.begin(), totals_.end(), row,
                                        [](std::int64_t value, const Totals& totals) { return value < totals.rows; });
    const std::size_t index =
        std::clamp<std::size_t>(static_cast<std::size_t>(std::distance(totals_.begin(), found)), 1, blocks_.size()) - 1;
    std::int64_t remaining = row - totals_[index].rows;
    std::int64_t line = totals_[index].lines;
    for (const LineInfo& info : blocks_[index].lines) {
        if (remaining < info.visibleRows()) {
            return {.line = {line}, .rowInLine = remaining};
        }
        remaining -= info.visibleRows();
        ++line;
    }
    return {.line = {std::max<std::int64_t>(line - 1, 0)}, .rowInLine = 0};
}

} // namespace transom
