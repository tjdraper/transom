#include "TransomCore/RowLayout.h"

#include "TransomCore/Characters.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <iterator>

namespace transom {

namespace {

constexpr std::int64_t kUnwrappedPieceBytes = 512;

double characterWidth(char32_t character, double x, const LayoutMetrics& metrics) {
    if (character >= 0x20 && character < 0x7F) {
        return metrics.cellWidth;
    }
    if (character == '\t') {
        const double tab = metrics.cellWidth * metrics.tabColumns;
        return tab - std::fmod(x, tab);
    }
    if (character == '\r' || extendsPrevious(character)) {
        return 0;
    }
    return isWide(character) ? metrics.wideWidth : metrics.cellWidth;
}

constexpr std::array<bool, 128> kBreaksAfter = [] {
    std::array<bool, 128> table{};
    for (const char character :
         {' ', '\t', ',', ';', '(', ')', '{', '}', '[', ']', '|', '&', '+', '-', '/', '=', '?'}) {
        table[static_cast<unsigned char>(character)] = true;
    }
    return table;
}();

bool canBreakAfter(char32_t character) {
    return character < 128 ? kBreaksAfter[static_cast<std::size_t>(character)] : isWide(character);
}

// Calls `visit(character, offset, byteCount)` until it returns false.
template <typename Visit> void forEachCharacter(const Rope& text, ByteRange range, Visit visit) {
    ByteOffset offset = range.start;
    while (offset < range.end) {
        const Rope::Chunk chunk = text.chunk(offset);
        const char* bytes = chunk.text.data();
        std::int64_t position = offset - chunk.start;
        const std::int64_t limit =
            std::min<std::int64_t>(static_cast<std::int64_t>(chunk.text.size()), range.end - chunk.start);
        while (position < limit) {
            const auto lead = static_cast<unsigned char>(bytes[position]);
            const DecodedCharacter decoded = lead < 0x80U ? DecodedCharacter{.character = lead, .bytes = 1}
                                                          : decodeUtf8(bytes + position, limit - position);
            if (!visit(decoded.character, chunk.start + position, decoded.bytes)) {
                return;
            }
            position += decoded.bytes;
        }
        offset = chunk.start + position;
    }
}

// Calls `emit(PieceStart)` for each piece after `from`, until it returns false.
template <typename Emit>
void layoutPieces(const Rope& text, ByteRange line, PieceStart from, const LayoutMetrics& metrics, Emit emit) {
    std::int64_t pieceStart = from.byte;
    double x = from.x;
    const ByteRange rest{.start = line.start + from.byte, .end = line.end};

    if (metrics.wrapWidth <= 0) {
        forEachCharacter(text, rest, [&](char32_t character, ByteOffset offset, int /*bytes*/) {
            const std::int64_t position = offset - line.start;
            if (position - pieceStart >= kUnwrappedPieceBytes && !extendsPrevious(character)) {
                pieceStart = position;
                if (!emit(PieceStart{.byte = position, .x = x})) {
                    return false;
                }
            }
            x += characterWidth(character, x, metrics);
            return true;
        });
        return;
    }

    std::int64_t breakByte = pieceStart;
    double breakX = 0;
    forEachCharacter(text, rest, [&](char32_t character, ByteOffset offset, int bytes) {
        const std::int64_t position = offset - line.start;
        double width = characterWidth(character, x, metrics);
        const bool hangs = character == ' ' && x <= metrics.wrapWidth;
        while (x + width > metrics.wrapWidth && position > pieceStart && !hangs && width > 0) {
            if (breakByte > pieceStart) {
                pieceStart = breakByte;
                x -= breakX;
            } else {
                pieceStart = position;
                x = 0;
            }
            breakByte = pieceStart;
            if (!emit(PieceStart{.byte = pieceStart, .x = 0})) {
                return false;
            }
            width = characterWidth(character, x, metrics);
        }
        x += width;
        if (canBreakAfter(character)) {
            breakByte = position + bytes;
            breakX = x;
        }
        return true;
    });
}

} // namespace

std::vector<PieceStart> layoutLine(const Rope& text, ByteRange line, const LayoutMetrics& metrics) {
    std::vector<PieceStart> pieces{{}};
    layoutPieces(text, line, {}, metrics, [&](PieceStart piece) {
        pieces.push_back(piece);
        return true;
    });
    return pieces;
}

bool extendLayout(std::vector<PieceStart>& pieces, const Rope& text, ByteRange line, const PieceStart& until,
                  const LayoutMetrics& metrics) {
    const auto isPast = [&](const PieceStart& piece) { return piece.x > until.x && piece.byte > until.byte; };
    if (isPast(pieces.back())) {
        return false;
    }
    bool isEnded = true;
    layoutPieces(text, line, pieces.back(), metrics, [&](PieceStart piece) {
        pieces.push_back(piece);
        isEnded = !isPast(piece);
        return isEnded;
    });
    return isEnded;
}

void updateLineLayout(std::vector<PieceStart>& pieces, const Rope& text, ByteRange line, const LineEdit& edit,
                      const LayoutMetrics& metrics) {
    auto keep = std::distance(pieces.begin(), std::ranges::lower_bound(pieces, edit.start, {}, &PieceStart::byte));
    // The piece before the edited one can grow or shrink too, when a word moves between them.
    keep = std::max<std::ptrdiff_t>(keep - 1, 1);

    std::vector<PieceStart> updated(pieces.begin(), pieces.begin() + keep);
    const std::int64_t change = edit.inserted - edit.removed;
    const std::int64_t editEnd = edit.start + edit.removed;
    auto old = std::ranges::lower_bound(pieces.begin() + keep, pieces.end(), editEnd, {}, &PieceStart::byte);
    layoutPieces(text, line, updated.back(), metrics, [&](PieceStart piece) {
        while (old != pieces.end() && old->byte + change < piece.byte) {
            ++old;
        }
        const bool resumes = old != pieces.end() && old->byte + change == piece.byte && old->byte > editEnd;
        if (!resumes) {
            updated.push_back(piece);
            return true;
        }
        const double shift = piece.x - old->x;
        for (; old != pieces.end(); ++old) {
            updated.push_back({.byte = old->byte + change, .x = old->x + shift});
        }
        return false;
    });
    pieces = std::move(updated);
}

double measureWidth(const Rope& text, ByteRange range, double startX, const LayoutMetrics& metrics) {
    double x = startX;
    forEachCharacter(text, range, [&](char32_t character, ByteOffset /*offset*/, int /*bytes*/) {
        x += characterWidth(character, x, metrics);
        return true;
    });
    return x - startX;
}

ByteOffset offsetAtWidth(const Rope& text, ByteRange range, double startX, double targetX,
                         const LayoutMetrics& metrics) {
    double x = startX;
    ByteOffset result = range.start;
    while (result < range.end) {
        const ByteOffset next = std::min(nextCharacterBoundary(text, result), range.end);
        const double width = measureWidth(text, {.start = result, .end = next}, x, metrics);
        if (x + width / 2 > targetX) {
            break;
        }
        x += width;
        result = next;
    }
    return result;
}

} // namespace transom
