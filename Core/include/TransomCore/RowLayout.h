#pragma once

#include "TransomCore/Rope.h"

#include <vector>

namespace transom {

struct LayoutMetrics {
    double cellWidth = 8;
    double wideWidth = 16;
    int tabColumns = 4;
    // Zero leaves lines unwrapped.
    double wrapWidth = 0;
    friend bool operator==(const LayoutMetrics&, const LayoutMetrics&) = default;
};

// Where a piece of a line starts. When wrapping, each piece is a visual row. When not, a long
// line is cut into pieces side by side, so a view only shapes the ones on screen.
struct PieceStart {
    std::int64_t byte = 0;
    double x = 0;
    friend bool operator==(const PieceStart&, const PieceStart&) = default;
};

struct LineEdit {
    std::int64_t start = 0;
    std::int64_t removed = 0;
    std::int64_t inserted = 0;
};

std::vector<PieceStart> layoutLine(const Rope& text, ByteRange line, const LayoutMetrics& metrics);

// Goes on from the last piece until one starts past an x position and a byte, or the line ends. Reports whether
// it ended.
bool extendLayout(std::vector<PieceStart>& pieces, const Rope& text, ByteRange line, const PieceStart& until,
                  const LayoutMetrics& metrics);

// Lays a wrapped line out again from the piece before the edit until the pieces line up with the old ones.
void updateLineLayout(std::vector<PieceStart>& pieces, const Rope& text, ByteRange line, const LineEdit& edit,
                      const LayoutMetrics& metrics);

double measureWidth(const Rope& text, ByteRange range, double startX, const LayoutMetrics& metrics);
ByteOffset offsetAtWidth(const Rope& text, ByteRange range, double startX, double targetX,
                         const LayoutMetrics& metrics);

} // namespace transom
