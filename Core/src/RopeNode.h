#pragma once

#include "TransomCore/Rope.h"

#include <cstdint>
#include <memory>
#include <string>
#include <string_view>
#include <utility>

namespace transom {

struct Rope::Node {
    // The lines' lengths, without their newlines. The first and the last can go on in a neighbor.
    struct Lengths {
        std::int64_t first = 0;
        std::int64_t last = 0;
        std::int64_t longest = 0;
    };

    TextMetrics metrics;
    Lengths lines;
    // How much of it hasn't arrived.
    std::int64_t missing = 0;
    int height = 1;
    // For a leaf that hasn't arrived, whether what comes after it starts a line.
    bool endsLine = false;
    std::shared_ptr<const Node> left;
    std::shared_ptr<const Node> right;
    std::shared_ptr<const std::string> storage;
    const char* data = nullptr;

    [[nodiscard]] bool isLeaf() const { return height == 1; }
    // A leaf has all of its text, or none of it.
    [[nodiscard]] bool isMissing() const { return isLeaf() && missing > 0; }
    [[nodiscard]] std::string_view text() const { return {data, static_cast<std::size_t>(metrics.bytes)}; }
};

namespace nodes {

using Pointer = std::shared_ptr<const Rope::Node>;

Pointer leaf(std::shared_ptr<const std::string> storage, std::string_view text);
Pointer missingLeaf(std::int64_t bytes, std::int64_t newlines, bool endsLine);
Pointer branch(Pointer left, Pointer right);
Pointer join(const Pointer& left, const Pointer& right);
std::pair<Pointer, Pointer> split(const Pointer& node, std::int64_t offset);

} // namespace nodes

} // namespace transom
