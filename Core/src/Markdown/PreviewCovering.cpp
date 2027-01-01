#include "PreviewBuilder.h"

#include "Letters.h"

#include <algorithm>
#include <iterator>
#include <utility>

// What only editing in the preview needs: a place on screen for everything that's written in the file.

namespace transom {

namespace {

using markdown::Origin;
using markdown::Tag;

constexpr std::string_view kLineEnds = "\r\n";
constexpr std::string_view kSpaces = " \t";

std::size_t index(ByteOffset offset) {
    return static_cast<std::size_t>(offset.value);
}

ByteOffset offsetOf(std::size_t index) {
    return {static_cast<std::int64_t>(index)};
}

std::string_view textOf(std::string_view file, ByteRange range) {
    return file.substr(index(range.start), static_cast<std::size_t>(range.length()));
}

std::size_t lineEnd(std::string_view file, std::size_t from) {
    return std::min(file.find_first_of(kLineEnds, from), file.size());
}

std::size_t nextLine(std::string_view file, std::size_t from) {
    const std::size_t newline = file.find('\n', from);
    return newline == std::string_view::npos ? file.size() : newline + 1;
}

bool hasOnly(std::string_view text, std::string_view characters) {
    return text.find_first_not_of(characters) == std::string_view::npos;
}

} // namespace

// Takes note of what the marks in a paragraph belong to.
void PreviewBuilder::noteForEditing(const Element& element) {
    if (markdown::isBlock(element.tag)) {
        // A paragraph with a tag such as `<div>` in it is several blocks, which share their marks.
        isInHtml_ = element.origin != Origin::Markdown;
        return;
    }
    if (element.tag == Tag::Text) {
        isInHtml_ = isInHtml_ || element.origin == Origin::HtmlBlock;
    } else if (element.tag != Tag::Break && element.origin != Origin::HtmlBlock && !element.source.isEmpty()) {
        spans_.push_back(element.source);
    }
}

PreviewRun PreviewBuilder::fenceRun(std::string_view text, ByteRange source, ByteRange span) {
    PreviewRun run;
    run.kind = PreviewRunKind::Fence;
    run.isVerbatim = textOf(file_, source) == text;
    run.source = source;
    run.span = span;
    run.textStart = static_cast<std::int64_t>(preview_.text_.size());
    run.textLength = static_cast<std::int64_t>(text.size());
    preview_.text_ += text;
    return run;
}

// Puts a block's fences around its runs, each with the line break that keeps it apart from the code. `text` is where
// that starts, or -1 when there's none, not even an empty line. Text then goes in front of the last fence.
void PreviewBuilder::addFences(std::int32_t index, const Element& element, ByteOffset text) {
    const std::size_t start = transom::index(element.source.start);
    const std::size_t firstEnd = lineEnd(file_, start);
    const char mark = start < file_.size() ? file_[start] : '\0';
    const std::size_t info = std::min(file_.find_first_not_of(mark, start), file_.size());
    const bool isFenced =
        (mark == '`' || mark == '~') && info >= start + 3 && (text.value < 0 || transom::index(text) > firstEnd);
    const auto first = static_cast<std::ptrdiff_t>(block(index).firstRun);
    std::vector<PreviewRun> code(preview_.runs_.begin() + first, preview_.runs_.end());
    if (!isFenced) {
        return;
    }
    const std::size_t end = transom::index(element.source.end);
    const std::size_t lastLine = file_.substr(0, end).rfind('\n') + 1;
    const std::size_t codeEnd = code.empty() ? transom::index(text.value < 0 ? offsetOf(firstEnd) : text)
                                             : transom::index(code.back().source.end);
    // It's the last line when that has no code.
    const std::size_t lastMark = std::min(file_.find_first_not_of(" \t>", lastLine), end);
    const std::string_view last = file_.substr(lastMark, end - lastMark);
    const std::size_t lastLength = std::min(last.find_first_not_of(mark), last.size());
    const bool isClosed = lastLine > firstEnd && codeEnd < lastMark && lastLength >= info - start &&
                          hasOnly(last.substr(lastLength), kSpaces);
    const ByteOffset withoutText = offsetOf(isClosed ? lastMark : end);
    const ByteOffset place = text.value >= 0 ? text : withoutText;
    const ByteRange span{.start = offsetOf(start), .end = std::max({offsetOf(end), place, offsetOf(codeEnd)})};
    std::vector<PreviewRun> runs;
    const auto add = [&](std::string_view shown, std::size_t from, std::size_t until) {
        runs.push_back(fenceRun(shown, {.start = offsetOf(from), .end = offsetOf(until)}, span));
    };
    add(file_.substr(start, firstEnd - start), start, firstEnd);
    if (transom::index(place) > firstEnd) {
        add("\n", firstEnd, transom::index(place));
    }
    if (code.empty()) {
        PreviewRun empty;
        empty.source = {.start = place, .end = place};
        empty.textStart = static_cast<std::int64_t>(preview_.text_.size());
        code.push_back(empty);
    }
    const std::size_t after = transom::index(code.back().source.end);
    runs.insert(runs.end(), code.begin(), code.end());
    if (isClosed) {
        if (after < lastMark) {
            add("\n", after, lastMark);
        }
        add(last, lastMark, end);
    }
    preview_.runs_.resize(static_cast<std::size_t>(first));
    preview_.runs_.insert(preview_.runs_.end(), runs.begin(), runs.end());
    block(index).runCount = static_cast<std::int32_t>(runs.size());
    block(index).source = span;
}

// The lines around a file's settings, as a block of code has its fences.
void PreviewBuilder::addFrontMatterFences(std::int32_t index, const Element& element) {
    const std::size_t start = transom::index(element.source.start);
    const std::size_t end = transom::index(element.source.end);
    const std::size_t firstEnd = lineEnd(file_, start);
    const std::size_t text = nextLine(file_, firstEnd);
    const std::size_t last = file_.substr(0, end).rfind('\n') + 1;
    const auto first = static_cast<std::ptrdiff_t>(block(index).firstRun);
    std::vector<PreviewRun> code(preview_.runs_.begin() + first, preview_.runs_.end());
    std::vector<PreviewRun> runs;
    const auto add = [&](std::string_view shown, std::size_t from, std::size_t until) {
        runs.push_back(fenceRun(shown, {.start = offsetOf(from), .end = offsetOf(until)}, element.source));
    };
    add(file_.substr(start, firstEnd - start), start, firstEnd);
    add("\n", firstEnd, text);
    if (code.empty() && text < last) {
        // An empty line.
        PreviewRun empty;
        empty.source = {.start = offsetOf(text), .end = offsetOf(text)};
        empty.textStart = static_cast<std::int64_t>(preview_.text_.size());
        code.push_back(empty);
    }
    runs.insert(runs.end(), code.begin(), code.end());
    if (!code.empty()) {
        add("\n", transom::index(code.back().source.end), last);
    }
    add(file_.substr(last, end - last), last, end);
    preview_.runs_.resize(static_cast<std::size_t>(first));
    preview_.runs_.insert(preview_.runs_.end(), runs.begin(), runs.end());
    block(index).runCount = static_cast<std::int32_t>(runs.size());
}

// From the first of its marks to the end of its last line.
ByteRange PreviewBuilder::coveredRange(const PreviewBlock& leaf, std::vector<PreviewRun>& runs) {
    ByteRange covered = runs.empty() ? leaf.source : ByteRange{.start = runs.front().source.start, .end = {}};
    for (const PreviewRun& run : runs) {
        covered.end = std::max(covered.end, run.source.end);
    }
    for (const ByteRange& span : spans_) {
        covered.start = std::min(covered.start, span.start);
        covered.end = std::max(covered.end, span.end);
    }
    if (!heading_.isEmpty()) {
        covered.start = std::min(covered.start, heading_.start);
    }
    const std::size_t end = index(covered.end);
    const std::size_t line = lineEnd(file_, end);
    const std::string_view rest = file_.substr(end, line - end);
    if (isInCell_) {
        // The spaces in front of the `|` are only how the table is written, up to where someone is typing.
        const std::size_t spaces = std::min(rest.find_first_not_of(kSpaces), rest.size());
        if (cursor_ > covered.end && cursor_ <= covered.end + static_cast<std::int64_t>(spaces)) {
            covered.end = cursor_;
        }
        return covered;
    }
    if (hasOnly(rest, heading_.isEmpty() ? " \t" : " \t#")) {
        covered.end = offsetOf(line);
    }
    // A `\` at the end of a line breaks it once there's something below. Until then, the empty line is where that goes.
    const std::size_t below = nextLine(file_, line);
    const bool isBroken = heading_.isEmpty() && rest.empty() && !runs.empty() &&
                          runs.back().kind == PreviewRunKind::Text && runs.back().isVerbatim &&
                          runs.back().source.end == covered.end && file_.substr(0, end).ends_with('\\') &&
                          line < file_.size() && hasOnly(file_.substr(below, lineEnd(file_, below) - below), kSpaces);
    if (isBroken) {
        PreviewRun added = runs.back();
        added.kind = PreviewRunKind::Break;
        added.isVerbatim = false;
        added.source = {.start = covered.end - 1, .end = offsetOf(below)};
        added.textStart = static_cast<std::int64_t>(preview_.text_.size());
        preview_.text_ += '\n';
        added.textLength = 1;
        --runs.back().textLength;
        runs.back().source.end = added.source.start;
        if (runs.back().textLength == 0) {
            runs.pop_back();
        }
        covered.end = added.source.end;
        runs.push_back(added);
    }
    return covered;
}

// The innermost of what a mark belongs to. It has to be asked for each mark in order, so that a long paragraph's marks
// are only gone through once.
ByteRange PreviewBuilder::spanAround(ByteRange mark) {
    while (startedSpans_ < spans_.size() && spans_[startedSpans_].start <= mark.start) {
        openSpans_.push_back(spans_[startedSpans_]);
        ++startedSpans_;
    }
    while (!openSpans_.empty() && openSpans_.back().end < mark.end) {
        openSpans_.pop_back();
    }
    if (!openSpans_.empty()) {
        return openSpans_.back();
    }
    return heading_.isEmpty() ? mark : heading_;
}

PreviewRun PreviewBuilder::markRun(ByteRange source, ByteRange span) {
    PreviewRun run;
    run.kind = PreviewRunKind::Mark;
    run.source = source;
    run.span = span;
    std::string text(textOf(file_, source));
    // It stays on its line on screen.
    run.isVerbatim = text.find_first_of(kLineEnds) == std::string::npos;
    std::ranges::replace(text, '\r', ' ');
    std::ranges::replace(text, '\n', ' ');
    run.textStart = static_cast<std::int64_t>(preview_.text_.size());
    run.textLength = static_cast<std::int64_t>(text.size());
    preview_.text_ += text;
    return run;
}

// Adds what's written between two runs, or before the first or after the last.
void PreviewBuilder::coverGap(ByteRange gap, std::vector<PreviewRun>& runs) {
    if (gap.isEmpty()) {
        return;
    }
    if (gap.start.value > 0 && file_[index(gap.start) - 1] == '\n' && !runs.empty()) {
        // What every line of a quote or an item starts with goes with the break before it.
        const std::string_view line = textOf(file_, gap);
        gap.start = gap.start + static_cast<std::int64_t>(std::min(line.find_first_not_of(" \t>"), line.size()));
        runs.back().source.end = gap.start;
        if (gap.isEmpty()) {
            return;
        }
    }
    const auto addSpaces = [&](ByteRange spaces) {
        PreviewRun run;
        if (!runs.empty() && runs.back().kind == PreviewRunKind::Text) {
            run.styles = runs.back().styles;
            run.link = runs.back().link;
        }
        run.source = spaces;
        run.textStart = static_cast<std::int64_t>(preview_.text_.size());
        run.textLength = spaces.length();
        preview_.text_ += textOf(file_, spaces);
        runs.push_back(run);
    };
    if (hasOnly(textOf(file_, gap), kSpaces)) {
        addSpaces(gap);
        return;
    }
    // `***` can be the end of one thing and of another around it.
    ByteOffset start = gap.start;
    const auto add = [&](ByteOffset end) {
        const ByteRange mark{.start = start, .end = end};
        if (!mark.isEmpty() && hasOnly(textOf(file_, mark), kSpaces)) {
            addSpaces(mark);
        } else if (!mark.isEmpty()) {
            runs.push_back(markRun(mark, spanAround(mark)));
        }
        start = end;
    };
    for (auto edge = std::ranges::upper_bound(spanEdges_, gap.start); edge != spanEdges_.end() && *edge < gap.end;
         ++edge) {
        add(*edge);
    }
    add(gap.end);
}

// Adds what its runs leave out, so that they follow one another without a gap.
void PreviewBuilder::coverLeaf(std::int32_t index) {
    const auto first = static_cast<std::ptrdiff_t>(block(index).firstRun);
    std::vector<PreviewRun> found(preview_.runs_.begin() + first, preview_.runs_.end());
    // The ways back from a footnote come after all that's written in it.
    const auto isWritten = [](const PreviewRun& run) { return run.isVerbatim || !run.source.isEmpty(); };
    const auto written = std::ranges::find_if(found.rbegin(), found.rend(), isWritten).base();
    const std::vector<PreviewRun> added(written, found.end());
    found.erase(written, found.end());
    const ByteRange covered = coveredRange(block(index), found);
    // Those around others come first.
    std::ranges::sort(spans_, [](const ByteRange& left, const ByteRange& right) {
        return left.start == right.start ? right.end < left.end : left.start < right.start;
    });
    spanEdges_.clear();
    for (const ByteRange& span : spans_) {
        spanEdges_.push_back(span.start);
        spanEdges_.push_back(span.end);
    }
    std::ranges::sort(spanEdges_);
    openSpans_.clear();
    startedSpans_ = 0;
    std::vector<PreviewRun> runs;
    ByteOffset place = covered.start;
    for (PreviewRun& run : found) {
        coverGap({.start = place, .end = run.source.start}, runs);
        place = std::max(place, run.source.end);
        // The spaces in front of a line break are only part of it, up to where someone is typing.
        const ByteRange typed{.start = run.source.start, .end = cursor_};
        if (!run.isVerbatim && run.source.start < cursor_ && cursor_ < run.source.end &&
            hasOnly(textOf(file_, typed), kSpaces)) {
            coverGap(typed, runs);
            run.source.start = cursor_;
        }
        const bool isEscaped = run.kind == PreviewRunKind::Text && !run.isVerbatim && run.textLength == 1 &&
                               run.source.length() == 2 && file_[transom::index(run.source.start)] == '\\';
        if (isEscaped) {
            const ByteOffset character = run.source.start + 1;
            runs.push_back(markRun({.start = run.source.start, .end = character}, run.source));
            run.source.start = character;
            run.isVerbatim = true;
        }
        const bool isReference = run.kind == PreviewRunKind::Text && !run.isVerbatim && run.link >= 0 &&
                                 textOf(file_, run.source).starts_with("[^");
        if (isReference) {
            run.kind = PreviewRunKind::Reference;
            runs.push_back(run);
            runs.push_back(markRun(run.source, run.source));
            continue;
        }
        runs.push_back(run);
        if (run.kind == PreviewRunKind::Image) {
            PreviewRun code = markRun(run.source, run.source);
            code.kind = PreviewRunKind::ImageCode;
            runs.push_back(code);
        }
    }
    coverGap({.start = place, .end = covered.end}, runs);
    const bool isAllMarks =
        std::ranges::all_of(runs, [](const PreviewRun& run) { return run.kind == PreviewRunKind::Mark; });
    if (isAllMarks || runs.back().kind == PreviewRunKind::Break) {
        PreviewRun empty;
        empty.source = {.start = covered.end, .end = covered.end};
        empty.textStart = static_cast<std::int64_t>(preview_.text_.size());
        runs.push_back(empty);
    }
    runs.insert(runs.end(), added.begin(), added.end());
    preview_.runs_.resize(static_cast<std::size_t>(first));
    preview_.runs_.insert(preview_.runs_.end(), runs.begin(), runs.end());
    block(index).runCount = static_cast<std::int32_t>(runs.size());
    block(index).source = covered;
}

// Those to show of the empty lines between two blocks. One is only what keeps the blocks apart, as is the last of
// several.
std::vector<ByteRange> PreviewBuilder::emptyLines(ByteRange between, bool isAtStart, bool isAtEnd) const {
    std::vector<ByteRange> lines;
    const std::size_t end = index(between.end);
    std::size_t start = index(between.start);
    while (start < end || (start == end && isAtEnd)) {
        const std::size_t until = lineEnd(file_, start);
        if (hasOnly(file_.substr(start, until - start), kSpaces)) {
            lines.push_back({.start = offsetOf(start), .end = offsetOf(until)});
        } else {
            // Something that doesn't show, such as where a link goes.
            lines.clear();
        }
        const std::size_t next = nextLine(file_, start);
        if (next >= file_.size() && !file_.substr(start).ends_with('\n')) {
            break;
        }
        start = next;
    }
    if (!isAtStart && !lines.empty()) {
        lines.erase(lines.begin());
    }
    if (!isAtEnd && lines.size() > (isAtStart ? 0U : 1U)) {
        lines.pop_back();
    }
    return lines;
}

void PreviewBuilder::addEmptyLines() {
    const std::vector<PreviewBlock> blocks = std::exchange(preview_.blocks_, {});
    const std::vector<PreviewRun> runs = std::exchange(preview_.runs_, {});
    std::vector<std::int32_t> moved(blocks.size());
    const auto add = [&](ByteRange between, bool isAtStart, bool isAtEnd) {
        for (const ByteRange& line : emptyLines(between, isAtStart, isAtEnd)) {
            PreviewBlock added;
            added.kind = PreviewBlockKind::Paragraph;
            added.hasSpacing = true;
            added.source = line;
            added.firstRun = static_cast<std::int32_t>(preview_.runs_.size());
            added.runCount = 1;
            added.end = static_cast<std::int32_t>(preview_.blocks_.size()) + 1;
            preview_.blocks_.push_back(added);
            PreviewRun run;
            run.source = line;
            run.textStart = static_cast<std::int64_t>(preview_.text_.size());
            run.textLength = line.length();
            preview_.text_ += textOf(file_, line);
            preview_.runs_.push_back(run);
        }
    };
    ByteOffset below{0};
    bool isAtStart = true;
    for (std::size_t first = 0; first < blocks.size(); first = static_cast<std::size_t>(blocks[first].end)) {
        const ByteRange source = blocks[first].source;
        if (source.start >= below) {
            const std::size_t newline = file_.substr(0, index(source.start)).rfind('\n');
            const std::size_t line = newline == std::string_view::npos ? 0 : newline + 1;
            add({.start = below, .end = offsetOf(line)}, isAtStart, false);
        }
        const auto shift = static_cast<std::int32_t>(preview_.blocks_.size() - first);
        const auto end = static_cast<std::size_t>(blocks[first].end);
        for (std::size_t each = first; each < end; ++each) {
            PreviewBlock block = blocks[each];
            moved[each] = static_cast<std::int32_t>(each) + shift;
            block.end += shift;
            const std::int32_t firstRun = block.firstRun;
            block.firstRun = static_cast<std::int32_t>(preview_.runs_.size());
            preview_.runs_.insert(preview_.runs_.end(), runs.begin() + firstRun,
                                  runs.begin() + firstRun + block.runCount);
            preview_.blocks_.push_back(block);
        }
        // Past the end, when it's on a line without an ending.
        const std::size_t last = index(source.end);
        const std::size_t next = nextLine(file_, last);
        const bool isLast = next == file_.size() && !file_.substr(std::min(last, file_.size())).ends_with('\n');
        below = std::max(below, isLast ? offsetOf(file_.size() + 1) : offsetOf(next));
        isAtStart = false;
    }
    if (index(below) <= file_.size()) {
        add({.start = below, .end = offsetOf(file_.size())}, isAtStart, true);
    }
    for (auto& [name, block] : preview_.names_) {
        block = moved.empty() ? block : moved[static_cast<std::size_t>(block)];
    }
}

// Takes note of what an item, a footnote, or a quote starts with.
void PreviewBuilder::noteMark(std::int32_t index, const Element& element) {
    PreviewBlock& added = block(index);
    const std::size_t start = transom::index(element.source.start);
    if (element.origin != Origin::Markdown || start >= file_.size()) {
        return;
    }
    std::size_t end = start + 1;
    std::string_view between = kSpaces;
    if (added.kind == PreviewBlockKind::Item) {
        end = std::min(file_.find_first_not_of("0123456789", start), file_.size() - 1) + 1;
    } else if (added.kind == PreviewBlockKind::Footnote) {
        end = std::min(file_.find("]:", start), file_.size() - 2) + 2;
    } else if (added.kind == PreviewBlockKind::Quote && file_[start] == '>') {
        between = " \t>";
    } else {
        return;
    }
    const std::size_t line = lineEnd(file_, start);
    std::size_t text = std::min(file_.find_first_not_of(between, end), line);
    if (added.task != PreviewTask::None) {
        text = std::min(file_.find_first_not_of(kSpaces, transom::index(element.taskSource.end)), line);
    }
    added.mark = {.start = offsetOf(start), .end = offsetOf(end)};
    added.markStart = static_cast<std::int64_t>(preview_.text_.size());
    added.markLength = added.mark.length();
    added.textStart = offsetOf(text);
    preview_.text_ += textOf(file_, added.mark);
}

// Has everything be as if nothing stood in for what's typed next.
void PreviewBuilder::takeOut(const markdown::TypingPlace& place) {
    for (PreviewBlock& block : preview_.blocks_) {
        block.source = place.original(block.source);
        block.taskSource = place.original(block.taskSource);
        block.mark = place.original(block.mark);
        block.textStart = place.original(block.textStart);
    }
    for (PreviewRun& run : preview_.runs_) {
        const std::string_view text =
            std::string_view(preview_.text_)
                .substr(static_cast<std::size_t>(run.textStart), static_cast<std::size_t>(run.textLength));
        const std::size_t found = text.find(markdown::TypingPlace::kStandIn);
        const ByteRange source = place.original(run.source);
        if (found != std::string_view::npos && source.length() < run.source.length()) {
            std::string without(text);
            without.erase(found, markdown::TypingPlace::kStandIn.size());
            run.textStart = static_cast<std::int64_t>(preview_.text_.size());
            run.textLength = static_cast<std::int64_t>(without.size());
            preview_.text_ += without;
        }
        run.source = source;
        run.span = place.original(run.span);
    }
}

} // namespace transom
