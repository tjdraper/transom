#include "TransomCore/Rope.h"

#include "RopeNode.h"

#include <algorithm>

namespace transom {

Rope Rope::missing(std::int64_t bytes, std::int64_t newlines) {
    return Rope(nodes::missingLeaf(bytes, newlines, false));
}

std::int64_t Rope::missingBytes() const {
    return root_ ? root_->missing : 0;
}

bool Rope::isMissingIn(ByteRange range) const {
    const MissingText next = nextMissing(range.start);
    return next.isFound && next.range.start < range.end;
}

MissingText Rope::nextMissing(ByteOffset from) const {
    if (missingBytes() == 0) {
        return {};
    }
    // The last place where the way down turned left, and something was missing on the right.
    struct Place {
        const Node* node = nullptr;
        std::int64_t start = 0;
        std::int64_t line = 0;
    };
    Place now{.node = root_.get()};
    Place later;
    const std::int64_t offset = std::max<std::int64_t>(from.value, 0);
    while (true) {
        if (now.node->missing == 0 || offset >= now.start + now.node->metrics.bytes) {
            if (later.node == nullptr) {
                return {};
            }
            now = later;
            later = {};
        }
        if (now.node->isLeaf()) {
            return {.isFound = true,
                    .range = {.start = {now.start}, .end = {now.start + now.node->metrics.bytes}},
                    .line = {now.line},
                    .newlines = now.node->metrics.newlines};
        }
        const Place right{.node = now.node->right.get(),
                          .start = now.start + now.node->left->metrics.bytes,
                          .line = now.line + now.node->left->metrics.newlines};
        if (offset < right.start && now.node->left->missing > 0) {
            if (right.node->missing > 0) {
                later = right;
            }
            now = {.node = now.node->left.get(), .start = now.start, .line = now.line};
        } else {
            now = right;
        }
    }
}

ArrivedLine Rope::arrivedLine(LineIndex line) const {
    const ByteOffset start = lineStart(line);
    if (missingBytes() == 0) {
        return {.isStarted = true, .range = {.start = start, .end = lineEnd(line)}};
    }
    // The newline before it is here, or whoever sent what comes after it said that a line starts there.
    const MissingText before = nextMissing(start - 1);
    const bool isInside = before.isFound && before.range.start < start && start < before.range.end;
    if (line.value > 0 && isInside) {
        return {.range = {.start = start, .end = start}};
    }
    const MissingText next = nextMissing(start);
    const ByteOffset end = lineEnd(line);
    if (next.isFound && next.range.start <= end) {
        return {.isStarted = true, .isCut = true, .range = {.start = start, .end = next.range.start}};
    }
    return {.isStarted = true, .range = {.start = start, .end = end}};
}

std::optional<Rope> Rope::filled(ByteOffset start, LineIndex line, bool startsLine, const Rope& piece,
                                 bool knowsNewlines) const {
    const ByteOffset end = start + piece.byteCount();
    if (start < ByteOffset{0} || end > endOffset()) {
        return std::nullopt;
    }
    NodePointer root = root_;
    for (ByteOffset from = start; from < end;) {
        const MissingText gap = Rope(root).nextMissing(from);
        if (!gap.isFound || gap.range.start >= end) {
            break;
        }
        const ByteRange here{.start = std::max(gap.range.start, start), .end = std::min(gap.range.end, end)};
        const Rope added = piece.slice({.start = {here.start - start}, .end = {here.end - start}});
        const std::int64_t addedLine = line.value + piece.line({here.start - start}).value;
        const std::int64_t before = addedLine - gap.line.value;
        const std::int64_t bytesBefore = here.start - gap.range.start;
        const std::int64_t bytesAfter = gap.range.end - here.end;
        const std::int64_t after = knowsNewlines ? gap.newlines - before - added.metrics().newlines : 0;
        const auto canHave = [](std::int64_t newlines, std::int64_t bytes) {
            return newlines >= 0 && newlines <= bytes;
        };
        if (!canHave(before, bytesBefore) || !canHave(after, bytesAfter)) {
            return std::nullopt;
        }
        const auto [left, rest] = nodes::split(root, gap.range.start.value);
        const auto [old, right] = nodes::split(rest, gap.range.length());
        // `old` is the whole leaf, since a part that's missing is never two.
        const NodePointer filled = nodes::join(
            nodes::join(nodes::missingLeaf(bytesBefore, before, here.start == start && startsLine), added.root_),
            nodes::missingLeaf(bytesAfter, after, old->endsLine));
        root = nodes::join(nodes::join(left, filled), right);
        from = here.end;
    }
    return Rope(std::move(root));
}

} // namespace transom
