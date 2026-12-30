#include "TransomCore/DocumentView.h"

#include <algorithm>
#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace transom {

void DocumentView::hiddenChanged(LineRange lines) {
    if (!isWrapped()) {
        return;
    }
    lines_.transform(lines.first, lines.end - lines.first, [&](LineIndex index, LineInfo& line) {
        if (line.isHidden != folded_.isHidden(index)) {
            line = infoOf(index, line.length);
        }
    });
}

void DocumentView::hide(const std::vector<Fold>& folds) {
    if (folds.empty()) {
        return;
    }
    folded_.fold(folds);
    const LineIndex last = std::ranges::max(folds, {}, &Fold::lastHidden).lastHidden;
    hiddenChanged({.first = std::ranges::min(folds, {}, &Fold::start).start, .end = last + 1});
    if (folded_.isHidden(anchor_.line)) {
        anchor_ = {.line = folded_.shownAtOrBefore(anchor_.line), .row = 0};
    }
    const auto shown = [&](ByteOffset offset) {
        const LineIndex line = rope().line(offset);
        return folded_.isHidden(line) ? document_->visibleEnd(folded_.shownAtOrBefore(line)) : offset;
    };
    for (Selection& selection : selections_) {
        // A selection around what's folded still has it.
        const ByteOffset head = shown(selection.head);
        if (head != selection.head || shown(selection.anchor) != selection.anchor) {
            selection = {.anchor = head, .head = head, .goalX = {}};
        }
    }
    normalizeSelections();
}

void DocumentView::toggleFold(LineIndex line, bool isWithNested) {
    commitMarkedText();
    const std::vector<Fold>& folds = folded_.folds();
    const auto folded = std::ranges::find(folds, line, &Fold::start);
    if (folded != folds.end()) {
        const LineIndex last = folded->lastHidden;
        folded_.unfold(line, isWithNested ? last : line);
        hiddenChanged({.first = line, .end = last + 1});
        return;
    }
    const std::optional<LineIndex> last = document_->foldEnd(line);
    if (!last) {
        return;
    }
    hide(isWithNested ? document_->foldsIn({.first = line, .end = *last + 1})
                      : document_->foldsIn({.first = line, .end = line + 1}));
}

std::optional<Fold> DocumentView::foldAround(LineIndex line) const {
    // Most blocks start close by, and looking from the start of a long file takes a while.
    for (std::int64_t reach = 256;; reach *= 8) {
        const LineIndex first{std::max<std::int64_t>(line.value - reach, 0)};
        std::vector<Fold> folds = document_->foldsIn({.first = first, .end = line + 1});
        std::erase_if(folds, [&](const Fold& fold) {
            const LineIndex last = fold.isEndShown ? fold.lastHidden + 1 : fold.lastHidden;
            return last < line || folded_.isFolded(fold.start);
        });
        if (!folds.empty()) {
            return folds.back();
        }
        if (first == LineIndex{0}) {
            return std::nullopt;
        }
    }
}

void DocumentView::foldAtCursors(bool isWithNested) {
    commitMarkedText();
    std::vector<Fold> found;
    for (const Selection& selection : selections_) {
        if (const std::optional<Fold> fold = foldAround(rope().line(selection.head))) {
            found.push_back(*fold);
            if (isWithNested) {
                const std::vector<Fold> nested =
                    document_->foldsIn({.first = fold->start + 1, .end = fold->lastHidden + 1});
                found.insert(found.end(), nested.begin(), nested.end());
            }
        }
    }
    hide(found);
}

void DocumentView::unfoldAtCursors(bool isWithNested) {
    commitMarkedText();
    for (const Selection& selection : selections_) {
        const LineIndex line = rope().line(selection.head);
        if (folded_.isFolded(line)) {
            toggleFold(line, isWithNested);
        }
    }
}

void DocumentView::foldAll() {
    commitMarkedText();
    hide(document_->foldsIn({.first = {0}, .end = {rope().lineCount()}}));
}

void DocumentView::unfoldAll() {
    folded_.clear();
    hiddenChanged({.first = {0}, .end = {rope().lineCount()}});
}

bool DocumentView::unfoldAround(ByteOffset offset) {
    const LineIndex line = rope().line(offset);
    if (!folded_.isHidden(line)) {
        return false;
    }
    const LineIndex first = folded_.shownAtOrBefore(line);
    const LineRange opened{.first = first, .end = folded_.lastHiddenAfter(first) + 1};
    folded_.unfoldAround(line);
    hiddenChanged(opened);
    return true;
}

std::vector<LineIndex> DocumentView::foldedLines() const {
    std::vector<LineIndex> lines = foldsToRestore_;
    for (const Fold& fold : folded_.folds()) {
        lines.push_back(fold.start);
    }
    return lines;
}

void DocumentView::restoreFolds() {
    if (foldsToRestore_.empty()) {
        return;
    }
    document_->prepareStyles(anchor_.line, anchor_.line + 1);
    if (!document_->hasCurrentTree()) {
        return;
    }
    std::vector<Fold> folds;
    // One that no longer starts there, since the file changed meanwhile, is left open.
    for (const LineIndex line : std::exchange(foldsToRestore_, {})) {
        if (line >= LineIndex{0} && line < LineIndex{rope().lineCount()}) {
            const std::vector<Fold> found = document_->foldsIn({.first = line, .end = line + 1});
            folds.insert(folds.end(), found.begin(), found.end());
        }
    }
    hide(folds);
    // A cursor that came back to a place inside one is shown.
    unfoldAround(selections_[static_cast<std::size_t>(primary_)].head);
}

ByteOffset DocumentView::pastFolded(ByteOffset offset, bool isForward) const {
    const LineIndex line = rope().line(offset);
    if (!folded_.isHidden(line)) {
        return offset;
    }
    const LineIndex shown = folded_.shownAtOrBefore(line);
    const LineIndex next = folded_.lastHiddenAfter(shown) + 1;
    return isForward && next < LineIndex{rope().lineCount()} ? rope().lineStart(next) : document_->visibleEnd(shown);
}

// A blank line has the guides of the block it's in, which the nearest code above and below it say.
void DocumentView::findGuides(const std::vector<LineRange>& shown) {
    guides_.clear();
    const int step = std::max(document_->indentation().columns, 1);
    constexpr std::int64_t kLongestIndent = 512;
    // In columns, or nothing for a blank line.
    const auto indentOf = [&](LineIndex line) -> std::optional<int> {
        const ByteRange range = arrivedLine(line).range;
        const std::string start =
            rope().string({.start = range.start, .end = std::min(range.end, range.start + kLongestIndent)});
        int columns = 0;
        for (const char character : start) {
            if (character == '\t') {
                columns += metrics_.tabColumns - (columns % metrics_.tabColumns);
            } else if (character == ' ') {
                ++columns;
            } else {
                return character == '\r' ? std::nullopt : std::optional(columns);
            }
        }
        return std::nullopt;
    };
    const auto nearest = [&](LineIndex line, std::int64_t direction) {
        constexpr std::int64_t kFarthest = 100;
        for (std::int64_t distance = 1; distance <= kFarthest; ++distance) {
            const LineIndex other = line + (direction * distance);
            if (other < LineIndex{0} || other >= LineIndex{rope().lineCount()}) {
                break;
            }
            if (const std::optional<int> indent = indentOf(other)) {
                return *indent;
            }
        }
        return 0;
    };
    // Not counting a column or two more, such as before the stars of a comment.
    const auto levels = [&](int columns) { return columns / step; };
    for (const LineRange& range : shown) {
        std::optional<int> blankLevels;
        for (LineIndex line = range.first; line < range.end; line = line + 1) {
            const std::optional<int> indent = indentOf(line);
            if (indent) {
                blankLevels.reset();
            } else if (!blankLevels) {
                const int above = nearest(line, -1);
                const int below = nearest(line, 1);
                blankLevels = above == below ? levels(above) : (std::min(above, below) / step) + 1;
            }
            guides_.emplace_back(line, indent ? levels(*indent) : *blankLevels);
        }
    }
}

std::int32_t DocumentView::guidesOf(LineIndex line) const {
    const auto found = std::ranges::lower_bound(guides_, line, {}, &std::pair<LineIndex, std::int32_t>::first);
    return found != guides_.end() && found->first == line ? found->second : 0;
}

} // namespace transom
