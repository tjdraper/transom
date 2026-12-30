#pragma once

#include "TransomCore/Document.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"

#include <cstdint>
#include <string>
#include <vector>

namespace transom {

// Which side's lines a change keeps. `Both` has mine first, and then theirs.
enum class ConflictChoice : std::uint8_t { Undecided, Mine, Theirs, Both };

// Some lines that differ, in each whole text. Either side can have none.
struct ComparedChange {
    LineRange mine;
    LineRange theirs;
    ByteRange mineBytes;
    ByteRange theirsBytes;
    [[nodiscard]] bool canKeepBoth() const { return !mineBytes.isEmpty() && !theirsBytes.isEmpty(); }
};

// A document's conflicts as two whole texts, the document's and one with the other side's lines in each conflict,
// and what differs between them, to be chosen change by change.
class ConflictComparison {
public:
    explicit ConflictComparison(const Rope& mine) : mine_(mine), theirs_(mine) {}

    // The lines a conflict covers in the document, and the other text for them. Add them in order. They can't overlap.
    void add(ByteRange conflict, const std::string& other);

    [[nodiscard]] Rope mine() const { return mine_; }
    [[nodiscard]] Rope theirs() const { return theirs_; }
    [[nodiscard]] std::int64_t count() const { return static_cast<std::int64_t>(changes_.size()); }
    [[nodiscard]] ComparedChange change(std::int64_t index) const { return changes_[static_cast<std::size_t>(index)]; }
    // What a choice makes of the document's text.
    [[nodiscard]] TextChange textChange(std::int64_t index, ConflictChoice choice) const;

private:
    [[nodiscard]] std::vector<ComparedChange> compare(ByteRange mine, ByteRange theirs) const;
    [[nodiscard]] bool isExact(const std::vector<ComparedChange>& changes, ByteRange mine, const Rope& other) const;

    Rope mine_;
    Rope theirs_;
    std::vector<ComparedChange> changes_;
};

} // namespace transom
