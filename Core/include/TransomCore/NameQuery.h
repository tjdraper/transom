#pragma once

#include "TransomCore/Positions.h"

#include <cstdint>
#include <string>
#include <vector>

namespace transom {

// How well a name matches what was typed.
class NameMatch {
public:
    [[nodiscard]] bool isMatch() const { return isMatch_; }
    // Higher is better. It means something only beside other names' for the same query.
    [[nodiscard]] std::int64_t score() const { return score_; }
    // The parts of the name that were typed, in order and apart.
    [[nodiscard]] std::int64_t partCount() const { return static_cast<std::int64_t>(parts_.size()); }
    [[nodiscard]] ByteRange part(std::int64_t index) const { return parts_[static_cast<std::size_t>(index)]; }

private:
    friend class NameQuery;
    bool isMatch_ = false;
    std::int64_t score_ = 0;
    std::vector<ByteRange> parts_;
};

// Finds names by their letters, as in the command palette. The letters of each word that's typed have to be in
// the name in order, though not together. It ranks as the runner's finding of files does.
class NameQuery {
public:
    explicit NameQuery(const std::string& typed);

    [[nodiscard]] bool isEmpty() const { return words_.empty(); }
    // An empty query matches every name alike.
    [[nodiscard]] NameMatch match(const std::string& name) const;

private:
    std::vector<std::u32string> words_;
    std::u32string whole_;
};

} // namespace transom
