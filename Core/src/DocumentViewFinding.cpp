#include "TransomCore/DocumentView.h"

#include "Finding/MatchList.h"

#include <algorithm>
#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace transom {

void DocumentView::search(const SearchQuery& query) {
    matches_->search(query);
}

std::string DocumentView::searchProblem() const {
    return matches_->pattern() == nullptr ? std::string() : matches_->pattern()->problem();
}

void DocumentView::searchInSelections(bool isLimited) {
    std::optional<std::vector<ByteRange>> ranges;
    if (isLimited) {
        ranges.emplace();
        for (const Selection& selection : selections_) {
            if (!selection.range().isEmpty()) {
                ranges->push_back(selection.range());
            }
        }
    }
    matches_->limit(std::move(ranges));
}

bool DocumentView::searchesInSelections() const {
    return matches_->limits().has_value();
}

SelectionSpans DocumentView::searchedSpans() const {
    SelectionSpans spans;
    if (const std::optional<std::vector<ByteRange>>& limits = matches_->limits()) {
        for (const ByteRange& range : *limits) {
            spans.push_back({.anchor = range.start, .head = range.end});
        }
    }
    return spans;
}

bool DocumentView::needsSearchJob() const {
    return matches_->needsJob();
}

SearchJob* DocumentView::startSearchJob() {
    return matches_->startJob(rope());
}

void DocumentView::finishSearchJob(SearchJob* job) {
    matches_->finishJob(*job, rope());
}

std::int64_t DocumentView::matchCount() const {
    return std::ssize(matches_->matches());
}

bool DocumentView::hasMoreMatches() const {
    return matches_->hasMore();
}

ByteRange DocumentView::match(std::int64_t index) const {
    return matches_->matches()[static_cast<std::size_t>(index)];
}

std::int64_t DocumentView::firstMatchAfter(ByteOffset offset) const {
    const std::vector<ByteRange>& matches = matches_->matches();
    return std::ranges::upper_bound(matches, offset, {}, &ByteRange::end) - matches.begin();
}

std::int64_t DocumentView::selectedMatch() const {
    const ByteRange selected = selections_[static_cast<std::size_t>(primary_)].range();
    const std::int64_t index = firstMatchAfter(selected.start);
    return index < matchCount() && match(index) == selected ? index : -1;
}

SearchStep DocumentView::selectMatch(std::int64_t index, bool isStartingOver) {
    const ByteRange found = match(index);
    setSelection(found.start, found.end);
    unfoldAround(found.start);
    unfoldAround(found.end);
    return isStartingOver ? SearchStep::StartedOver : SearchStep::Found;
}

SearchStep DocumentView::goToMatch(bool isBackward) {
    commitMarkedText();
    if (matchCount() == 0) {
        return SearchStep::NoneFound;
    }
    const ByteRange from = selections_[static_cast<std::size_t>(primary_)].range();
    if (isBackward) {
        // The one before the first that ends after where the selection starts.
        const std::int64_t index = firstMatchAfter(from.start) - 1;
        return index >= 0 ? selectMatch(index, false) : selectMatch(matchCount() - 1, true);
    }
    return goToMatchFrom(selectedMatch() >= 0 ? from.end : from.start);
}

SearchStep DocumentView::goToMatchFrom(ByteOffset offset) {
    commitMarkedText();
    if (matchCount() == 0) {
        return SearchStep::NoneFound;
    }
    std::int64_t index = firstMatchAfter(offset);
    if (index < matchCount() && match(index).start < offset) {
        ++index;
    }
    return index < matchCount() ? selectMatch(index, false) : selectMatch(0, true);
}

void DocumentView::selectMatches() {
    commitMarkedText();
    SelectionSpans spans;
    for (const ByteRange& match : matches_->matches()) {
        spans.push_back({.anchor = match.start, .head = match.end});
    }
    selectSpans(spans);
}

std::string DocumentView::replacementFor(ByteRange match, const std::string& with) const {
    std::string text = matches_->pattern()->replacement(rope(), match, with);
    const bool isConverted = document_->lineEnding() == LineEnding::CrLf && text.find('\r') == std::string::npos;
    return isConverted ? Document::withLineEndings(text, LineEnding::CrLf) : text;
}

SearchStep DocumentView::replaceMatch(const std::string& replacement) {
    commitMarkedText();
    const std::int64_t index = selectedMatch();
    if (index < 0) {
        return goToMatch(false);
    }
    const ByteRange range = match(index);
    const Rope text = Rope::fromText(replacementFor(range, replacement));
    const ByteOffset caret = range.start + text.byteCount();
    applyEdits({{.range = range, .text = text}}, {{.anchor = caret, .head = caret, .goalX = {}}},
               Document::EditKind::Other);
    return goToMatchFrom(caret);
}

std::int64_t DocumentView::replaceMatches(const std::string& replacement) {
    commitMarkedText();
    std::vector<Edit> edits;
    edits.reserve(matches_->matches().size());
    for (const ByteRange& range : matches_->matches()) {
        edits.push_back({.range = range, .text = Rope::fromText(replacementFor(range, replacement))});
    }
    applyEdits(edits, Document::EditKind::Other);
    return std::ssize(edits);
}

} // namespace transom
