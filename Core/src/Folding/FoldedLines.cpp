#include "TransomCore/FoldedLines.h"

#include <algorithm>
#include <iterator>
#include <utility>

namespace transom {

namespace {

// Moves a fold with an edit. False when it has to open.
bool move(Fold& fold, const ChangedLines& lines) {
    const std::int64_t added = lines.insertedNewlines - lines.removedNewlines;
    const LineIndex last = lines.first + lines.removedNewlines;
    const auto shift = [&] {
        fold.start = fold.start + added;
        fold.lastHidden = fold.lastHidden + added;
        return true;
    };
    if (lines.first > fold.lastHidden) {
        return true;
    }
    if (last < fold.start) {
        return shift();
    }
    // What's added or taken away right after the last hidden line isn't hidden, as when a line is moved past it.
    if (lines.first == fold.lastHidden && lines.startsAtLineEnd &&
        (lines.removedNewlines == 0 || lines.endsAtLineEnd)) {
        return true;
    }
    if (last == fold.start) {
        const bool isOneLine = lines.removedNewlines == 0 && lines.insertedNewlines == 0;
        const bool isAboveCode = lines.first < fold.start || lines.isBeforeCode;
        return isOneLine || (isAboveCode && shift());
    }
    if (lines.first > fold.start && last <= fold.lastHidden) {
        fold.lastHidden = fold.lastHidden + added;
        return true;
    }
    return false;
}

} // namespace

bool FoldedLines::isFolded(LineIndex start) const {
    return std::ranges::binary_search(folds_, start, {}, &Fold::start);
}

void FoldedLines::fold(const std::vector<Fold>& folds) {
    folds_.insert(folds_.end(), folds.begin(), folds.end());
    std::erase_if(folds_, [](const Fold& fold) { return fold.lastHidden <= fold.start; });
    // The newest of two that start in the same line comes last, and is the one that's kept.
    std::ranges::reverse(folds_);
    std::ranges::stable_sort(folds_, {}, &Fold::start);
    const auto repeats = std::ranges::unique(folds_, {}, &Fold::start);
    folds_.erase(repeats.begin(), repeats.end());
    findRuns();
}

bool FoldedLines::unfold(LineIndex first, LineIndex last) {
    const std::size_t opened =
        std::erase_if(folds_, [&](const Fold& fold) { return first <= fold.start && fold.start <= last; });
    if (opened > 0) {
        findRuns();
    }
    return opened > 0;
}

bool FoldedLines::unfoldAround(LineIndex line) {
    if (!isHidden(line)) {
        return false;
    }
    std::erase_if(folds_, [&](const Fold& fold) { return fold.start < line && line <= fold.lastHidden; });
    findRuns();
    return true;
}

void FoldedLines::clear() {
    folds_.clear();
    hidden_.clear();
}

bool FoldedLines::textChanged(const ChangedLines& lines) {
    if (folds_.empty()) {
        return false;
    }
    std::vector<Fold> kept;
    kept.reserve(folds_.size());
    for (Fold fold : folds_) {
        if (move(fold, lines) && fold.lastHidden > fold.start) {
            kept.push_back(fold);
        }
    }
    const bool isAnyOpened = kept.size() < folds_.size();
    folds_ = std::move(kept);
    if (isAnyOpened || lines.insertedNewlines != lines.removedNewlines) {
        findRuns();
    }
    return isAnyOpened;
}

void FoldedLines::findRuns() {
    hidden_.clear();
    for (const Fold& fold : folds_) {
        const LineIndex first = fold.start + 1;
        if (!hidden_.empty() && first <= hidden_.back().last + 1) {
            hidden_.back().last = std::max(hidden_.back().last, fold.lastHidden);
        } else {
            hidden_.push_back({.first = first, .last = fold.lastHidden, .hiddenBefore = hiddenCount()});
        }
    }
}

const FoldedLines::Run* FoldedLines::runAtOrBefore(LineIndex line) const {
    const auto after = std::ranges::upper_bound(hidden_, line, {}, &Run::first);
    return after == hidden_.begin() ? nullptr : &*std::prev(after);
}

bool FoldedLines::isHidden(LineIndex line) const {
    const Run* run = runAtOrBefore(line);
    return run != nullptr && line <= run->last;
}

std::int64_t FoldedLines::hiddenBefore(LineIndex line) const {
    const Run* run = runAtOrBefore(line);
    if (run == nullptr) {
        return 0;
    }
    return line > run->last ? run->through() : run->hiddenBefore + (line.value - run->first.value);
}

LineIndex FoldedLines::shownAtOrBefore(LineIndex line) const {
    const Run* run = runAtOrBefore(line);
    return run != nullptr && line <= run->last ? run->first - 1 : line;
}

LineIndex FoldedLines::lastHiddenAfter(LineIndex line) const {
    const Run* run = runAtOrBefore(line + 1);
    return run != nullptr && run->first == line + 1 ? run->last : line;
}

LineIndex FoldedLines::lineAt(std::int64_t place) const {
    // How many lines show before each run only grows from one to the next.
    const auto after = std::ranges::lower_bound(hidden_, place, {},
                                                [](const Run& run) { return run.first.value - run.hiddenBefore - 1; });
    return {after == hidden_.begin() ? place : place + std::prev(after)->through()};
}

} // namespace transom
