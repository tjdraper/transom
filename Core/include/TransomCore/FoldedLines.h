#pragma once

#include "TransomCore/Positions.h"

#include <cstdint>
#include <vector>

namespace transom {

// The lines a fold hides: those after `start`, up to and including `lastHidden`.
struct Fold {
    LineIndex start;
    LineIndex lastHidden;
    // Whether the block's last line still shows, as with a closing bracket.
    bool isEndShown = false;
    friend bool operator==(const Fold& left, const Fold& right) {
        return left.start == right.start && left.lastHidden == right.lastHidden;
    }
};

// What an edit does to a text's lines. The first one is where the edit starts.
struct ChangedLines {
    LineIndex first;
    std::int64_t removedNewlines = 0;
    std::int64_t insertedNewlines = 0;
    // Whether there's only indentation in front of the edit.
    bool isBeforeCode = false;
    bool startsAtLineEnd = false;
    bool endsAtLineEnd = false;
};

// What's folded in one view of a text. A fold can be inside another, and both stay when the outer one opens.
class FoldedLines {
public:
    [[nodiscard]] const std::vector<Fold>& folds() const { return folds_; }
    [[nodiscard]] bool isFolded(LineIndex start) const;
    void fold(const std::vector<Fold>& folds);
    // Opens those that start in a line between two, both included. Returns whether there were any.
    bool unfold(LineIndex first, LineIndex last);
    // Opens every fold that hides a line. Returns whether there were any.
    bool unfoldAround(LineIndex line);
    void clear();
    // Moves them with the text. One whose edge was edited opens, and then this returns true.
    bool textChanged(const ChangedLines& lines);

    [[nodiscard]] bool isHidden(LineIndex line) const;
    [[nodiscard]] std::int64_t hiddenCount() const { return hidden_.empty() ? 0 : hidden_.back().through(); }
    [[nodiscard]] std::int64_t hiddenBefore(LineIndex line) const;
    // The line itself, or the one above the lines it's hidden with.
    [[nodiscard]] LineIndex shownAtOrBefore(LineIndex line) const;
    // The line itself, or the last of the hidden ones that come right after it.
    [[nodiscard]] LineIndex lastHiddenAfter(LineIndex line) const;
    // Which line shows at a place among those that do.
    [[nodiscard]] LineIndex lineAt(std::int64_t place) const;

private:
    // Lines next to each other that are hidden, by however many folds.
    struct Run {
        LineIndex first;
        LineIndex last;
        std::int64_t hiddenBefore = 0;
        [[nodiscard]] std::int64_t through() const { return hiddenBefore + (last.value - first.value) + 1; }
    };

    void findRuns();
    // The run that holds a line, or the one before it. Null when there's none.
    [[nodiscard]] const Run* runAtOrBefore(LineIndex line) const;

    // By their first line, with one for each.
    std::vector<Fold> folds_;
    std::vector<Run> hidden_;
};

} // namespace transom
