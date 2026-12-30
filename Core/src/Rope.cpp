#include "TransomCore/Rope.h"

#include "RopeNode.h"

#include <algorithm>
#include <array>
#include <cstring>
#include <iterator>
#include <system_error>
#include <thread>
#include <utility>
#include <vector>

namespace transom {

namespace {
constexpr std::int64_t kMaximumLeafBytes = 4096;
constexpr std::int64_t kParallelLoadBytes = std::int64_t{4} * 1024 * 1024;
// Slices smaller than this are copied, so a one-character undo step doesn't keep a whole leaf alive.
constexpr std::int64_t kCopiedSliceBytes = 1024;

// What a part that hasn't arrived reads as.
constexpr std::size_t kFillerBytes = 4096;
constexpr std::array<char, kFillerBytes> kFiller = [] {
    std::array<char, kFillerBytes> spaces{};
    spaces.fill(' ');
    return spaces;
}();

// How much of a whole there is at `part` of `size`, if it's spread evenly.
std::int64_t estimated(std::int64_t part, std::int64_t size, std::int64_t whole) {
    return static_cast<std::int64_t>(static_cast<double>(part) / static_cast<double>(size) *
                                     static_cast<double>(whole));
}

bool isContinuation(char byte) {
    return (static_cast<unsigned char>(byte) & 0xC0U) == 0x80U;
}
} // namespace

TextMetrics TextMetrics::measure(std::string_view text) {
    TextMetrics metrics{.bytes = static_cast<std::int64_t>(text.size())};
    std::int64_t continuations = 0;
    std::int64_t fourByte = 0;
    const char* cursor = text.data();
    std::size_t remaining = text.size();
    while (remaining > 0) {
        // Byte-sized counters keep this loop vectorized, and 255 is the most they hold.
        const std::size_t count = std::min<std::size_t>(remaining, 255);
        std::uint8_t blockNewlines = 0;
        std::uint8_t blockContinuations = 0;
        std::uint8_t blockFourByte = 0;
        for (std::size_t index = 0; index < count; ++index) {
            const auto byte = static_cast<unsigned char>(cursor[index]);
            blockNewlines += static_cast<std::uint8_t>(byte == '\n');
            blockContinuations += static_cast<std::uint8_t>((byte & 0xC0U) == 0x80U);
            blockFourByte += static_cast<std::uint8_t>(byte >= 0xF0U);
        }
        metrics.newlines += blockNewlines;
        continuations += blockContinuations;
        fourByte += blockFourByte;
        cursor += count;
        remaining -= count;
    }
    metrics.utf16Units = metrics.bytes - continuations + fourByte;
    return metrics;
}

namespace {

using Node = Rope::Node;
using NodePointer = std::shared_ptr<const Node>;

Node::Lengths measureLines(std::string_view text) {
    Node::Lengths lines;
    std::size_t start = 0;
    bool isFirst = true;
    while (true) {
        const std::size_t end = text.find('\n', start);
        const auto length = static_cast<std::int64_t>((end == std::string_view::npos ? text.size() : end) - start);
        lines.longest = std::max(lines.longest, length);
        if (std::exchange(isFirst, false)) {
            lines.first = length;
        }
        if (end == std::string_view::npos) {
            lines.last = length;
            return lines;
        }
        start = end + 1;
    }
}

NodePointer makeLeaf(std::string text) {
    auto storage = std::make_shared<const std::string>(std::move(text));
    const std::string_view view = *storage;
    return nodes::leaf(std::move(storage), view);
}

NodePointer balanced(const NodePointer& left, const NodePointer& right) {
    if (right->height > left->height + 1) {
        if (right->left->height > right->right->height) {
            return nodes::branch(nodes::branch(left, right->left->left),
                                 nodes::branch(right->left->right, right->right));
        }
        return nodes::branch(nodes::branch(left, right->left), right->right);
    }
    if (left->height > right->height + 1) {
        if (left->right->height > left->left->height) {
            return nodes::branch(nodes::branch(left->left, left->right->left),
                                 nodes::branch(left->right->right, right));
        }
        return nodes::branch(left->left, nodes::branch(left->right, right));
    }
    return nodes::branch(left, right);
}

NodePointer build(const std::vector<NodePointer>& leaves, std::size_t first, std::size_t count) {
    if (count == 0) {
        return nullptr;
    }
    if (count == 1) {
        return leaves[first];
    }
    const std::size_t half = count / 2;
    return nodes::branch(build(leaves, first, half), build(leaves, first + half, count - half));
}

// Null when the edit doesn't fit inside one leaf.
NodePointer replaceInLeaf(const NodePointer& node, std::int64_t start, std::int64_t end, std::string_view text) {
    if (node->isMissing()) {
        return nullptr;
    }
    if (node->isLeaf()) {
        const std::int64_t length = node->metrics.bytes - (end - start) + static_cast<std::int64_t>(text.size());
        if (length <= 0 || length > kMaximumLeafBytes) {
            return nullptr;
        }
        const std::string_view old = node->text();
        std::string updated;
        updated.reserve(static_cast<std::size_t>(length));
        updated.append(old.substr(0, static_cast<std::size_t>(start)));
        updated.append(text);
        updated.append(old.substr(static_cast<std::size_t>(end)));
        return makeLeaf(std::move(updated));
    }
    const std::int64_t leftBytes = node->left->metrics.bytes;
    if (end <= leftBytes) {
        auto left = replaceInLeaf(node->left, start, end, text);
        return left ? nodes::branch(std::move(left), node->right) : nullptr;
    }
    if (start >= leftBytes) {
        auto right = replaceInLeaf(node->right, start - leftBytes, end - leftBytes, text);
        return right ? nodes::branch(node->left, std::move(right)) : nullptr;
    }
    return nullptr;
}

void copy(const Node* node, std::int64_t start, std::int64_t end, char* output) {
    if (node == nullptr || start >= end) {
        return;
    }
    if (node->isMissing()) {
        std::memset(output, ' ', static_cast<std::size_t>(end - start));
        return;
    }
    if (node->isLeaf()) {
        std::memcpy(output, node->data + start, static_cast<std::size_t>(end - start));
        return;
    }
    const std::int64_t leftBytes = node->left->metrics.bytes;
    if (start < leftBytes) {
        copy(node->left.get(), start, std::min(end, leftBytes), output);
    }
    if (end > leftBytes) {
        const std::int64_t taken = std::max<std::int64_t>(leftBytes - start, 0);
        copy(node->right.get(), std::max<std::int64_t>(start - leftBytes, 0), end - leftBytes, output + taken);
    }
}

} // namespace

nodes::Pointer nodes::leaf(std::shared_ptr<const std::string> storage, std::string_view text) {
    auto node = std::make_shared<Node>();
    node->metrics = TextMetrics::measure(text);
    node->lines = measureLines(text);
    node->storage = std::move(storage);
    node->data = text.data();
    return node;
}

nodes::Pointer nodes::missingLeaf(std::int64_t bytes, std::int64_t newlines, bool endsLine) {
    if (bytes <= 0) {
        return nullptr;
    }
    auto node = std::make_shared<Node>();
    node->metrics = {.bytes = bytes, .utf16Units = bytes, .newlines = newlines};
    node->missing = bytes;
    node->endsLine = endsLine;
    return node;
}

nodes::Pointer nodes::branch(Pointer left, Pointer right) {
    auto node = std::make_shared<Node>();
    node->metrics = left->metrics + right->metrics;
    const Node::Lengths& before = left->lines;
    const Node::Lengths& after = right->lines;
    node->lines = {.first = before.first + (left->metrics.newlines == 0 ? after.first : 0),
                   .last = after.last + (right->metrics.newlines == 0 ? before.last : 0),
                   .longest = std::max({before.longest, after.longest, before.last + after.first})};
    node->missing = left->missing + right->missing;
    node->height = std::max(left->height, right->height) + 1;
    node->left = std::move(left);
    node->right = std::move(right);
    return node;
}

nodes::Pointer nodes::join(const Pointer& left, const Pointer& right) {
    if (!left) {
        return right;
    }
    if (!right) {
        return left;
    }
    if (left->isLeaf() && right->isLeaf() && !left->isMissing() && !right->isMissing() &&
        left->metrics.bytes + right->metrics.bytes <= kMaximumLeafBytes) {
        return makeLeaf(std::string(left->text()).append(right->text()));
    }
    if (left->height > right->height + 1) {
        return balanced(left->left, join(left->right, right));
    }
    if (right->height > left->height + 1) {
        return balanced(join(left, right->left), right->right);
    }
    return nodes::branch(left, right);
}

std::pair<nodes::Pointer, nodes::Pointer> nodes::split(const Pointer& node, std::int64_t offset) {
    if (!node || offset <= 0) {
        return {nullptr, node};
    }
    if (offset >= node->metrics.bytes) {
        return {node, nullptr};
    }
    if (node->isMissing()) {
        // Nobody edits a text that's still arriving, so where its lines are cut doesn't matter.
        const std::int64_t newlines = estimated(offset, node->metrics.bytes, node->metrics.newlines);
        return {missingLeaf(offset, newlines, false),
                missingLeaf(node->metrics.bytes - offset, node->metrics.newlines - newlines, node->endsLine)};
    }
    if (node->isLeaf()) {
        const std::string_view text = node->text();
        const auto position = static_cast<std::size_t>(offset);
        return {nodes::leaf(node->storage, text.substr(0, position)),
                nodes::leaf(node->storage, text.substr(position))};
    }
    const std::int64_t leftBytes = node->left->metrics.bytes;
    if (offset <= leftBytes) {
        auto [before, after] = split(node->left, offset);
        return {before, join(after, node->right)};
    }
    auto [before, after] = split(node->right, offset - leftBytes);
    return {join(node->left, before), after};
}

Rope Rope::fromText(std::string text) {
    if (text.empty()) {
        return {};
    }
    auto storage = std::make_shared<const std::string>(std::move(text));
    const std::string_view view = *storage;
    std::vector<std::string_view> pieces;
    pieces.reserve(view.size() / kMaximumLeafBytes + 1);
    for (std::size_t start = 0; start < view.size();) {
        std::size_t end = std::min(start + static_cast<std::size_t>(kMaximumLeafBytes), view.size());
        while (end < view.size() && end > start + 1 && isContinuation(view[end])) {
            --end;
        }
        pieces.push_back(view.substr(start, end - start));
        start = end;
    }

    std::vector<NodePointer> leaves(pieces.size());
    const auto measurePieces = [&](std::size_t first, std::size_t last) {
        for (std::size_t index = first; index < last; ++index) {
            leaves[index] = nodes::leaf(storage, pieces[index]);
        }
    };
    if (std::cmp_less(view.size(), kParallelLoadBytes)) {
        measurePieces(0, pieces.size());
    } else {
        const std::size_t workers = std::clamp<std::size_t>(std::thread::hardware_concurrency(), 1, 8);
        std::vector<std::thread> threads;
        threads.reserve(workers);
        for (std::size_t worker = 0; worker < workers; ++worker) {
            const std::size_t first = pieces.size() * worker / workers;
            const std::size_t last = pieces.size() * (worker + 1) / workers;
            // An exception that reached Swift would end the app, so without a thread, measure here.
            try {
                threads.emplace_back(measurePieces, first, last);
            } catch (const std::system_error&) {
                measurePieces(first, last);
            }
        }
        for (auto& thread : threads) {
            thread.join();
        }
    }
    return Rope(build(leaves, 0, leaves.size()));
}

std::int64_t Rope::longestLine() const {
    return root_ ? root_->lines.longest : 0;
}

TextMetrics Rope::metrics() const {
    return root_ ? root_->metrics : TextMetrics{};
}

ByteRange Rope::clamped(ByteRange range) const {
    const ByteOffset start = std::clamp(range.start, ByteOffset{0}, endOffset());
    return {.start = start, .end = std::clamp(range.end, start, endOffset())};
}

Rope Rope::slice(ByteRange requested) const {
    const ByteRange range = clamped(requested);
    if (range.isEmpty()) {
        return {};
    }
    if (range.length() < kCopiedSliceBytes) {
        return fromText(string(range));
    }
    auto [before, rest] = nodes::split(root_, range.start.value);
    return Rope(nodes::split(rest, range.length()).first);
}

Rope Rope::replacing(ByteRange requested, const Rope& replacement) const {
    const ByteRange range = clamped(requested);
    if (root_ && replacement.byteCount() < kMaximumLeafBytes) {
        const std::string text = replacement.string();
        if (auto updated = replaceInLeaf(root_, range.start.value, range.end.value, text)) {
            return Rope(std::move(updated));
        }
    }
    auto [before, rest] = nodes::split(root_, range.start.value);
    auto after = nodes::split(rest, range.length()).second;
    return Rope(nodes::join(nodes::join(before, replacement.root_), after));
}

std::string Rope::string(ByteRange requested) const {
    const ByteRange range = clamped(requested);
    std::string output(static_cast<std::size_t>(range.length()), ' ');
    copyBytes(range, output.data());
    return output;
}

void Rope::copyBytes(ByteRange range, char* buffer) const {
    copy(root_.get(), range.start.value, range.end.value, buffer);
}

Rope::Chunk Rope::chunk(ByteOffset offset) const {
    if (!root_ || offset < ByteOffset{0} || offset >= endOffset()) {
        return {.text = {}, .start = endOffset()};
    }
    const Node* node = root_.get();
    std::int64_t start = 0;
    while (!node->isLeaf()) {
        const std::int64_t leftBytes = node->left->metrics.bytes;
        if (offset.value < start + leftBytes) {
            node = node->left.get();
        } else {
            start += leftBytes;
            node = node->right.get();
        }
    }
    if (node->isMissing()) {
        const std::int64_t end = start + node->metrics.bytes;
        const std::int64_t filled = (offset.value - start) / std::ssize(kFiller) * std::ssize(kFiller);
        const std::int64_t length = std::min(end - start - filled, static_cast<std::int64_t>(kFiller.size()));
        return {.text = {kFiller.data(), static_cast<std::size_t>(length)}, .start = {start + filled}};
    }
    return {.text = node->text(), .start = {start}};
}

Utf16Offset Rope::utf16(ByteOffset offset) const {
    if (offset >= endOffset()) {
        return {metrics().utf16Units};
    }
    const Node* node = root_.get();
    std::int64_t remaining = std::max<std::int64_t>(offset.value, 0);
    std::int64_t units = 0;
    while (!node->isLeaf()) {
        if (remaining < node->left->metrics.bytes) {
            node = node->left.get();
        } else {
            remaining -= node->left->metrics.bytes;
            units += node->left->metrics.utf16Units;
            node = node->right.get();
        }
    }
    if (node->isMissing()) {
        return {units + remaining};
    }
    return {units + TextMetrics::measure(node->text().substr(0, static_cast<std::size_t>(remaining))).utf16Units};
}

ByteOffset Rope::byte(Utf16Offset offset) const {
    if (offset.value >= metrics().utf16Units) {
        return endOffset();
    }
    const Node* node = root_.get();
    std::int64_t remaining = std::max<std::int64_t>(offset.value, 0);
    std::int64_t bytes = 0;
    while (!node->isLeaf()) {
        if (remaining < node->left->metrics.utf16Units) {
            node = node->left.get();
        } else {
            remaining -= node->left->metrics.utf16Units;
            bytes += node->left->metrics.bytes;
            node = node->right.get();
        }
    }
    if (node->isMissing()) {
        return {bytes + remaining};
    }
    const std::string_view text = node->text();
    std::size_t position = 0;
    while (remaining > 0 && position < text.size()) {
        const auto lead = static_cast<unsigned char>(text[position]);
        const std::int64_t units = lead >= 0xF0U ? 2 : 1;
        if (units > remaining) {
            break;
        }
        remaining -= units;
        ++position;
        while (position < text.size() && isContinuation(text[position])) {
            ++position;
        }
    }
    return {bytes + static_cast<std::int64_t>(position)};
}

LineIndex Rope::line(ByteOffset offset) const {
    if (offset >= endOffset()) {
        return {metrics().newlines};
    }
    const Node* node = root_.get();
    std::int64_t remaining = std::max<std::int64_t>(offset.value, 0);
    std::int64_t newlines = 0;
    while (!node->isLeaf()) {
        if (remaining < node->left->metrics.bytes) {
            node = node->left.get();
        } else {
            remaining -= node->left->metrics.bytes;
            newlines += node->left->metrics.newlines;
            node = node->right.get();
        }
    }
    if (node->isMissing()) {
        return {newlines + estimated(remaining, node->metrics.bytes, node->metrics.newlines)};
    }
    const std::string_view text = node->text().substr(0, static_cast<std::size_t>(remaining));
    return {newlines + std::count(text.begin(), text.end(), '\n')};
}

ByteOffset Rope::lineStart(LineIndex line) const {
    if (line.value <= 0) {
        return {0};
    }
    if (line.value > metrics().newlines) {
        return endOffset();
    }
    const Node* node = root_.get();
    std::int64_t remaining = line.value;
    std::int64_t bytes = 0;
    while (!node->isLeaf()) {
        if (remaining <= node->left->metrics.newlines) {
            node = node->left.get();
        } else {
            remaining -= node->left->metrics.newlines;
            bytes += node->left->metrics.bytes;
            node = node->right.get();
        }
    }
    if (node->isMissing()) {
        const bool isAtEnd = remaining == node->metrics.newlines && node->endsLine;
        // Every line before it has at least its newline.
        const std::int64_t about =
            std::max(remaining, estimated(remaining, node->metrics.newlines + 1, node->metrics.bytes));
        return {bytes + (isAtEnd ? node->metrics.bytes : about)};
    }
    const char* start = node->data;
    const char* cursor = start;
    const char* limit = start + node->metrics.bytes;
    while (remaining > 0) {
        cursor = static_cast<const char*>(std::memchr(cursor, '\n', static_cast<std::size_t>(limit - cursor))) + 1;
        --remaining;
    }
    return {bytes + (cursor - start)};
}

ByteOffset Rope::boundary(ByteOffset offset) const {
    offset = std::clamp(offset, ByteOffset{0}, endOffset());
    while (offset > ByteOffset{0} && offset < endOffset()) {
        const Chunk found = chunk(offset);
        if (!isContinuation(found.text[static_cast<std::size_t>(offset - found.start)])) {
            break;
        }
        offset = offset - 1;
    }
    return offset;
}

ByteOffset Rope::lineEnd(LineIndex line) const {
    return line.value >= metrics().newlines ? endOffset() : lineStart(line + 1) - 1;
}

} // namespace transom
