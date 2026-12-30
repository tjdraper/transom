#pragma once

#include "TransomCore/Positions.h"

#include <cstdint>
#include <functional>
#include <span>
#include <vector>

namespace transom {

struct LineInfo {
    std::int64_t length = 0;
    // An estimate until `isExact`, so a long log can be wrapped without reading all of it.
    std::int64_t rows = 1;
    bool isExact = false;
    // Folded away, and then it has no rows.
    bool isHidden = false;
};

// The visual rows each line takes up when lines are wrapped, for turning a scroll position into a line and
// back.
class LineTable {
public:
    struct Location {
        LineIndex line;
        std::int64_t rowInLine = 0;
    };

    LineTable();
    void reset(std::vector<LineInfo> lines);
    void replace(LineIndex first, std::int64_t count, std::span<const LineInfo> replacement);
    void update(LineIndex line, const LineInfo& info);
    void transform(LineIndex first, std::int64_t count, const std::function<void(LineIndex, LineInfo&)>& change);

    [[nodiscard]] LineInfo at(LineIndex line) const;
    [[nodiscard]] std::int64_t lineCount() const;
    [[nodiscard]] std::int64_t rowCount() const;
    [[nodiscard]] std::int64_t firstRow(LineIndex line) const;
    [[nodiscard]] Location locate(std::int64_t row) const;

private:
    struct Block {
        std::vector<LineInfo> lines;
        std::int64_t rows = 0;
        void summarize();
    };
    struct Totals {
        std::int64_t lines = 0;
        std::int64_t rows = 0;
    };

    [[nodiscard]] std::size_t blockHolding(LineIndex line) const;
    void refreshTotals() const;
    void invalidateTotals(std::size_t block);

    std::vector<Block> blocks_;
    mutable std::vector<Totals> totals_;
    mutable std::size_t validTotals_ = 0;
};

} // namespace transom
