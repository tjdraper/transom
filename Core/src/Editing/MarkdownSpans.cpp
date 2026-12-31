#include "MarkdownSpans.h"

#include "../Markdown/BlockReader.h"
#include "../Markdown/InlineReader.h"
#include "../Markdown/Letters.h"
#include "../Markdown/TypingPlace.h"
#include "TransomCore/Characters.h"

#include <algorithm>
#include <array>
#include <bit>
#include <iterator>
#include <utility>

namespace transom {

namespace {

using markdown::kNoNode;
using markdown::NodeKind;

constexpr std::uint32_t kLinkStyle = 16;

std::uint32_t styleOf(NodeKind kind) {
    switch (kind) {
    case NodeKind::Emphasis:
        return 1;
    case NodeKind::Strong:
        return 2;
    case NodeKind::Strikethrough:
        return 4;
    case NodeKind::CodeSpan:
        return 8;
    case NodeKind::Link:
        return kLinkStyle;
    default:
        return 0;
    }
}

std::string_view markOf(NodeKind kind, bool isOther = false) {
    switch (kind) {
    case NodeKind::Emphasis:
        return isOther ? "_" : "*";
    case NodeKind::Strong:
        return isOther ? "__" : "**";
    case NodeKind::Strikethrough:
        return "~~";
    default:
        return "`";
    }
}

bool isBlankText(std::string_view text) {
    for (std::size_t offset = 0; offset < text.size();) {
        const DecodedCharacter next = decodeUtf8(text.data() + offset, static_cast<std::int64_t>(text.size() - offset));
        if (!markdown::isUnicodeSpace(next.character)) {
            return false;
        }
        offset += static_cast<std::size_t>(next.bytes);
    }
    return true;
}

std::size_t longestRun(std::string_view text, char character) {
    std::size_t longest = 0;
    std::size_t length = 0;
    for (const char each : text) {
        length = each == character ? length + 1 : 0;
        longest = std::max(longest, length);
    }
    return longest;
}

// How many of a character end a text, or start one.
std::size_t runBefore(std::string_view text, char character) {
    return text.size() - (text.find_last_not_of(character) + 1);
}
std::size_t runAfter(std::string_view text, char character) {
    return std::min(text.find_first_not_of(character), text.size());
}

} // namespace

// MARK: Reading

MarkdownSpans::Reading::Reading(std::string_view text) : tree(markdown::BlockReader(text, {}).read()) {
    const auto find = [&](NodeId from) {
        tree.walk(from, [&](NodeId id, bool isEntering) {
            const Node& node = tree[id];
            if (isEntering && (node.kind == NodeKind::Paragraph || node.kind == NodeKind::Heading ||
                               node.kind == NodeKind::TableCell)) {
                const ByteRange source =
                    node.content.isEmpty() ? node.source : node.content.source(0, node.content.size());
                blocks.push_back({.id = id,
                                  .kind = node.kind,
                                  .text = {.start = static_cast<std::size_t>(source.start.value),
                                           .end = static_cast<std::size_t>(source.end.value)}});
            }
        });
    };
    find(markdown::Tree::kRoot);
    for (const auto& [label, footnote] : tree.footnotes) {
        find(footnote);
    }
    isRead.resize(blocks.size());
}

void MarkdownSpans::Reading::readInside(std::size_t block) {
    if (!isRead[block]) {
        isRead[block] = true;
        markdown::InlineReader(tree, blocks[block].id, {}).read();
    }
}

MarkdownSpans::Shown MarkdownSpans::Reading::shown(std::size_t block) const {
    Shown result;
    std::array<int, 5> depths{};
    const auto add = [&](std::string_view text, std::size_t source, bool isVerbatim, std::uint32_t more = 0) {
        std::uint32_t style = more;
        for (std::size_t index = 0; index < depths.size(); ++index) {
            style |= depths.at(index) > 0 ? 1U << index : 0U;
        }
        for (std::size_t offset = 0; offset < text.size(); ++offset) {
            result.text += text[offset];
            result.styles.push_back(style);
            result.sources.push_back(source + (isVerbatim ? offset : 0));
        }
    };
    tree.walk(blocks[block].id, [&](NodeId id, bool isEntering) {
        const Node& node = tree[id];
        const std::uint32_t style = styleOf(node.kind);
        if (style != 0 && node.kind != NodeKind::CodeSpan) {
            const auto index = static_cast<std::size_t>(std::countr_zero(style));
            depths.at(index) += isEntering ? 1 : -1;
            return;
        }
        if (!isEntering || id == blocks[block].id) {
            return;
        }
        const Range source = rangeOf(node);
        if (node.kind == NodeKind::Text) {
            add(node.literal, source.start, node.isVerbatim);
        } else if (node.kind == NodeKind::CodeSpan || node.kind == NodeKind::Html) {
            for (const auto& piece : node.content.pieces(0, node.content.size())) {
                add(piece.text, static_cast<std::size_t>(piece.source.start.value), piece.isVerbatim, style);
            }
        } else if (node.kind == NodeKind::SoftBreak || node.kind == NodeKind::HardBreak) {
            add("\n", source.start, false);
        } else if (node.kind == NodeKind::FootnoteReference) {
            add(node.label, source.start, false);
        }
    });
    return result;
}

MarkdownSpans::MarkdownSpans(std::string_view text, const std::vector<Selection>& selections)
    : text_(text), selections_(selections), reading_(text) {
    for (std::size_t block = 0; block < reading_.blocks.size(); ++block) {
        const Range inside = reading_.blocks[block].text;
        const bool isNeeded = std::ranges::any_of(selections_, [&](const Selection& selection) {
            const ByteRange range = selection.range();
            return std::cmp_less_equal(range.start.value, inside.end) &&
                   std::cmp_greater_equal(range.end.value, inside.start);
        });
        if (isNeeded) {
            reading_.readInside(block);
        }
    }
}

MarkdownSpans::Range MarkdownSpans::rangeOf(const Node& node) {
    return {.start = static_cast<std::size_t>(node.source.start.value),
            .end = static_cast<std::size_t>(node.source.end.value)};
}

MarkdownSpans::Span MarkdownSpans::spanOf(NodeId id) const {
    const Node& node = reading_.tree[id];
    const Range whole = rangeOf(node);
    if (node.kind == NodeKind::CodeSpan) {
        const ByteRange inside = node.content.source(0, node.content.size());
        return {.id = id,
                .whole = whole,
                .inside = {.start = static_cast<std::size_t>(inside.start.value),
                           .end = static_cast<std::size_t>(inside.end.value)}};
    }
    std::size_t length = node.kind == NodeKind::Emphasis ? 1 : 2;
    if (node.kind == NodeKind::Strikethrough && !slice(whole).starts_with("~~")) {
        length = 1;
    }
    return {.id = id, .whole = whole, .inside = {.start = whole.start + length, .end = whole.end - length}};
}

std::vector<MarkdownSpans::Span> MarkdownSpans::spansIn(std::size_t block, NodeKind kind) const {
    std::vector<Span> spans;
    int depth = 0;
    reading_.tree.walk(reading_.blocks[block].id, [&](NodeId id, bool isEntering) {
        if (reading_.tree[id].kind != kind || id == reading_.blocks[block].id) {
            return;
        }
        if (isEntering && depth == 0) {
            spans.push_back(spanOf(id));
        }
        depth += isEntering ? 1 : -1;
    });
    return spans;
}

std::optional<std::size_t> MarkdownSpans::blockAt(std::size_t offset) const {
    for (std::size_t block = 0; block < reading_.blocks.size(); ++block) {
        const Range inside = reading_.blocks[block].text;
        if (inside.start <= offset && offset <= inside.end) {
            return block;
        }
    }
    return std::nullopt;
}

// Whether text can start at a place that's in no block of text, since its line has nothing but marks.
bool MarkdownSpans::isEmptyPlace(std::size_t offset) const {
    bool isOther = false;
    reading_.tree.walk(markdown::Tree::kRoot, [&](NodeId id, bool isEntering) {
        const Node& node = reading_.tree[id];
        const Range source = rangeOf(node);
        const bool isKept = node.kind == NodeKind::CodeBlock || node.kind == NodeKind::HtmlBlock ||
                            node.kind == NodeKind::FrontMatter || node.kind == NodeKind::Table;
        isOther = isOther || (isEntering && isKept && source.start <= offset && offset <= source.end);
    });
    // Also before the spaces that a paragraph's line starts with.
    const std::size_t next = text_.find_first_not_of(" \t", offset);
    const std::string_view before = text_.substr(0, offset);
    const std::string_view line = before.substr(before.find_last_of('\n') + 1);
    const auto block = next == std::string_view::npos ? std::nullopt : blockAt(next);
    const bool isBeforeText = block && reading_.blocks[*block].kind == NodeKind::Paragraph &&
                              line.find_first_not_of(" \t>") == std::string_view::npos;
    return (!isOther && isBeforeText) ||
           (!isOther && markdown::TypingPlace::of(text_, {static_cast<std::int64_t>(offset)}).has_value());
}

// The word that a place is inside of, and not only beside.
std::optional<MarkdownSpans::Range> MarkdownSpans::wordAround(std::size_t offset, Range within) const {
    const auto isWord = [&](std::size_t start) {
        const auto left = static_cast<std::int64_t>(within.end - start);
        return classify(decodeUtf8(text_.data() + start, left).character) == CharacterClass::Word;
    };
    const auto before = [&](std::size_t place) {
        do {
            --place;
        } while (place > within.start && (static_cast<unsigned char>(text_[place]) & 0xC0U) == 0x80U);
        return place;
    };
    Range word{.start = offset, .end = offset};
    while (word.start > within.start && isWord(before(word.start))) {
        word.start = before(word.start);
    }
    while (word.end < within.end && isWord(word.end)) {
        const auto left = static_cast<std::int64_t>(within.end - word.end);
        word.end += static_cast<std::size_t>(decodeUtf8(text_.data() + word.end, left).bytes);
    }
    return word.start < offset && offset < word.end ? std::optional(word) : std::nullopt;
}

// MARK: At a cursor

MarkdownSpans::AtCursor MarkdownSpans::atCursor(std::size_t cursor, NodeKind kind) const {
    const std::optional<std::size_t> block = blockAt(cursor);
    if (!block) {
        return isEmptyPlace(cursor) ? atBlank(cursor, kind) : AtCursor{};
    }
    std::optional<Span> innermost;
    // In code or an address, marks are only text.
    bool isVerbatim = false;
    reading_.tree.walk(reading_.blocks[*block].id, [&](NodeId id, bool isEntering) {
        const Node& node = reading_.tree[id];
        const Range source = rangeOf(node);
        if (!isEntering || id == reading_.blocks[*block].id) {
            return;
        }
        if (node.kind == kind && source.start <= cursor && cursor <= source.end) {
            innermost = spanOf(id);
        } else if (source.start < cursor && cursor < source.end) {
            isVerbatim = isVerbatim || node.kind == NodeKind::CodeSpan || node.kind == NodeKind::Html ||
                         (node.kind == NodeKind::Link && !slice(source).starts_with('['));
        }
    });
    if (innermost) {
        // At its end, what's typed next is outside of it, or in it again.
        if (cursor == innermost->inside.end) {
            return {.target = {}, .edits = {}, .place = innermost->whole.end, .isPossible = true};
        }
        if (cursor == innermost->whole.end) {
            return {.target = {}, .edits = {}, .place = innermost->inside.end, .isPossible = true};
        }
        return {.target = innermost->inside, .edits = {}, .place = cursor, .isPossible = true};
    }
    if (const auto word = wordAround(cursor, reading_.blocks[*block].text)) {
        return {.target = word, .edits = {}, .place = cursor, .isPossible = true};
    }
    return isVerbatim ? AtCursor{} : atBlank(cursor, kind);
}

MarkdownSpans::AtCursor MarkdownSpans::atBlank(std::size_t cursor, NodeKind kind) const {
    const std::string_view before = text_.substr(0, cursor);
    const std::string_view after = text_.substr(cursor);
    const char character = markOf(kind).front();
    for (const char mark : {character, kind == NodeKind::Emphasis || kind == NodeKind::Strong ? '_' : character}) {
        const std::size_t count = runBefore(before, mark);
        const std::size_t length = markOf(kind).size();
        const bool isMarked = kind == NodeKind::Emphasis ? count % 2 == 1 : count >= length;
        if (count == runAfter(after, mark) && isMarked) {
            // There's still nothing in them.
            return {.target = {},
                    .edits = {{.start = cursor - length, .end = cursor, .text = {}, .isClosing = false},
                              {.start = cursor, .end = cursor + length, .text = {}, .isClosing = false}},
                    .place = cursor,
                    .isPossible = true};
        }
    }
    // A space typed at the end of something bold keeps it from being bold, and belongs after it.
    const std::size_t word = before.find_last_not_of(" \t") + 1;
    for (const bool isOther : {false, true}) {
        const std::string mark(markOf(kind, isOther));
        if (word == cursor || !after.starts_with(mark)) {
            continue;
        }
        const std::string spaces(before.substr(word));
        const std::size_t end = cursor + mark.size();
        std::string fixed(before.substr(0, word));
        fixed.append(mark).append(spaces).append(text_.substr(end));
        const std::vector<Selection> place{Selection{
            .anchor = {static_cast<std::int64_t>(word)}, .head = {static_cast<std::int64_t>(word)}, .goalX = {}}};
        const MarkdownSpans spans(fixed, place);
        const auto block = spans.blockAt(word);
        const auto found = block ? spans.spansIn(*block, kind) : std::vector<Span>{};
        if (std::ranges::any_of(found, [&](const Span& span) { return span.inside.end == word; })) {
            return {.target = {},
                    .edits = {{.start = word, .end = cursor, .text = {}, .isClosing = false},
                              {.start = end, .end = end, .text = spaces, .isClosing = false}},
                    .place = end,
                    .isPossible = true};
        }
    }
    const std::string mark(markOf(kind));
    return {.target = {},
            .edits = {{.start = cursor, .end = cursor, .text = mark, .isClosing = false},
                      {.start = cursor, .end = cursor, .text = mark, .isClosing = true}},
            .place = cursor,
            .isPossible = true};
}

// MARK: Changing what's marked

std::optional<FormattedMarkdown> MarkdownSpans::toggled(NodeKind kind) const {
    std::vector<Range> targets;
    std::vector<MarkdownEdit> edits;
    std::vector<Selection> selections = selections_;
    bool isPossible = false;
    for (Selection& selection : selections) {
        const ByteRange range = selection.range();
        if (!range.isEmpty()) {
            targets.push_back({.start = static_cast<std::size_t>(range.start.value),
                               .end = static_cast<std::size_t>(range.end.value)});
            continue;
        }
        AtCursor found = atCursor(static_cast<std::size_t>(range.start.value), kind);
        if (found.target) {
            targets.push_back(*found.target);
        }
        if (found.isPossible && !found.target) {
            isPossible = true;
            selection.anchor = selection.head = {static_cast<std::int64_t>(found.place)};
            std::ranges::move(found.edits, std::back_inserter(edits));
        }
    }
    // With text to change, a cursor that isn't at any has nothing to do.
    if (!targets.empty()) {
        return changed(kind, targets, selections_);
    }
    return isPossible ? std::optional(formatted(std::move(edits), selections)) : std::nullopt;
}

// It's only taken off when all of it has it.
bool MarkdownSpans::isAdding(NodeKind kind, const std::vector<Range>& targets, bool& isAnything) const {
    const std::uint32_t style = styleOf(kind);
    bool isAll = true;
    isAnything = false;
    for (std::size_t block = 0; block < reading_.blocks.size(); ++block) {
        if (!reading_.isRead[block]) {
            continue;
        }
        const Shown shown = reading_.shown(block);
        for (std::size_t index = 0; index < shown.text.size(); ++index) {
            const bool isTarget =
                !markdown::isSpace(shown.text[index]) && std::ranges::any_of(targets, [&](const Range& target) {
                    return target.contains(shown.sources[index]);
                });
            isAnything = isAnything || isTarget;
            isAll = isAll && (!isTarget || (shown.styles[index] & style) != 0);
        }
    }
    return !isAll;
}

std::optional<FormattedMarkdown> MarkdownSpans::changed(NodeKind kind, const std::vector<Range>& targets,
                                                        const std::vector<Selection>& selections) const {
    bool isAnything = false;
    const bool isAdded = isAdding(kind, targets, isAnything);
    if (!isAnything) {
        return std::nullopt;
    }
    constexpr std::array<Attempt, 8> kAttempts = {{{false, false, false},
                                                   {true, false, false},
                                                   {false, true, false},
                                                   {true, true, false},
                                                   {false, false, true},
                                                   {true, false, true},
                                                   {false, true, true},
                                                   {true, true, true}}};
    struct Trial {
        std::size_t block = 0;
        std::size_t attempt = 0;
        Change change;
    };
    // What reads well in one block can take something else than in another.
    std::vector<Trial> trials;
    const auto prepare = [&](Trial& trial) {
        trial.change = {.kind = kind,
                        .isAdding = isAdded,
                        .targets = {},
                        .spans = {},
                        .attempt = kAttempts.at(trial.attempt),
                        .runs = {},
                        .edits = {}};
        const Range inside = reading_.blocks[trial.block].text;
        for (const Range& target : targets) {
            if (target.meets(inside)) {
                trial.change.targets.push_back(
                    {.start = std::max(target.start, inside.start), .end = std::min(target.end, inside.end)});
            }
        }
        change(trial.block, trial.change);
    };
    for (std::size_t block = 0; block < reading_.blocks.size(); ++block) {
        const Range inside = reading_.blocks[block].text;
        if (reading_.isRead[block] &&
            std::ranges::any_of(targets, [&](const Range& target) { return target.meets(inside); })) {
            trials.push_back({.block = block, .attempt = 0, .change = {}});
            prepare(trials.back());
        }
    }
    constexpr int kMostReadings = 64;
    for (int count = 0; count < kMostReadings && !trials.empty(); ++count) {
        std::vector<MarkdownEdit> edits;
        for (const Trial& trial : trials) {
            std::ranges::copy(trial.change.edits, std::back_inserter(edits));
        }
        FormattedMarkdown result = formatted(std::move(edits), selections);
        Reading after(applied(text_, result.changes));
        const auto same = std::ranges::mismatch(reading_.blocks, after.blocks, {}, &Block::kind, &Block::kind);
        const auto sameCount = static_cast<std::size_t>(std::distance(reading_.blocks.begin(), same.in1));
        const bool isSame = same.in1 == reading_.blocks.end() && same.in2 == after.blocks.end();
        std::vector<std::size_t> wrong;
        for (std::size_t index = 0; index < trials.size(); ++index) {
            const std::size_t block = trials[index].block;
            if (isSame) {
                after.readInside(block);
                if (!isAsMeant(block, trials[index].change, after.shown(block))) {
                    wrong.push_back(index);
                }
            } else if (index == 0 || block <= sameCount) {
                // The last one before the blocks aren't the same any more.
                wrong = {index};
            }
        }
        if (wrong.empty()) {
            return result;
        }
        for (const std::size_t index : wrong) {
            if (++trials[index].attempt < kAttempts.size()) {
                prepare(trials[index]);
            }
        }
        std::erase_if(trials, [&](const Trial& trial) { return trial.attempt >= kAttempts.size(); });
    }
    return std::nullopt;
}

void MarkdownSpans::change(std::size_t block, Change& change) const {
    const auto isTouched = [&](const Span& span) {
        return std::ranges::any_of(change.targets, [&](const Range& target) {
            if (target.meets(span.whole)) {
                return true;
            }
            const Range between = target.start >= span.whole.end ? Range{.start = span.whole.end, .end = target.start}
                                                                 : Range{.start = target.end, .end = span.whole.start};
            return change.isAdding && isBlankText(slice(between));
        });
    };
    for (const Span& span : spansIn(block, change.kind)) {
        if (isTouched(span)) {
            change.spans.push_back(span);
        }
    }
    addRuns(unitsOf(reading_.blocks[block].id, false, change), change);
    std::ranges::sort(change.runs, {}, &Range::start);
    if (change.kind == NodeKind::CodeSpan) {
        addCodeMarks(change);
        if (change.attempt.isEscaped) {
            escapeCode(block, change);
        }
    } else {
        addMarks(change);
    }
}

std::vector<MarkdownSpans::Unit> MarkdownSpans::unitsOf(NodeId parent, bool isInKind, Change& change) const {
    const markdown::Tree& tree = reading_.tree;
    const bool isCode = change.kind == NodeKind::CodeSpan;
    std::vector<Unit> units;
    const auto isTarget = [&](const Range& source) {
        return std::ranges::any_of(change.targets, [&](const Range& target) { return target.meets(source); });
    };
    for (NodeId id = tree[parent].firstChild; id != kNoNode; id = tree[id].next) {
        const Node& node = tree[id];
        const Range source = rangeOf(node);
        const bool isWanted = change.isAdding ? isInKind || isTarget(source) : isInKind && !isTarget(source);
        const bool isTouched =
            isInKind || std::ranges::any_of(change.spans, [&](const Span& span) { return span.id == id; });
        const bool isBareLink = node.kind == NodeKind::Link && !slice(source).starts_with('[');
        if (node.kind == change.kind && isTouched) {
            if (isCode) {
                for (const auto& piece : node.content.pieces(0, node.content.size())) {
                    Node text;
                    text.literal = piece.text;
                    text.source = piece.source;
                    text.isVerbatim = piece.isVerbatim;
                    addText(text, true, change, units);
                }
            } else {
                std::ranges::move(unitsOf(id, true, change), std::back_inserter(units));
            }
        } else if (node.kind == NodeKind::Text) {
            addText(node, isInKind, change, units);
        } else if (node.kind == NodeKind::SoftBreak || (node.kind == NodeKind::HardBreak && !isCode)) {
            units.push_back(
                {.source = source, .isWanted = isWanted, .isBlank = true, .isPunctuation = false, .literal = {}});
        } else if (isCode && isBareLink && !slice(source).starts_with('<')) {
            std::ranges::move(unitsOf(id, isInKind, change), std::back_inserter(units));
        } else if (node.firstChild != kNoNode && node.kind != NodeKind::Image && !isBareLink &&
                   node.kind != change.kind) {
            const std::vector<Unit> inside = unitsOf(id, isInKind, change);
            const bool isAll =
                std::ranges::all_of(inside, [](const Unit& unit) { return unit.isWanted || unit.isBlank; }) &&
                std::ranges::any_of(inside, [](const Unit& unit) { return !unit.isBlank; });
            if (!isAll || isCode) {
                addRuns(inside, change);
            }
            units.push_back({.source = source,
                             .isWanted = isAll && !isCode,
                             .isBlank = false,
                             .isPunctuation = false,
                             .literal = {}});
        } else {
            units.push_back({.source = source,
                             .isWanted = isWanted && !isCode && node.kind != change.kind,
                             .isBlank = false,
                             .isPunctuation = false,
                             .literal = {}});
        }
    }
    return units;
}

// A unit for each stretch of a text that's all blank or not, wanted or not, and so on.
void MarkdownSpans::addText(const Node& node, bool isInKind, const Change& change, std::vector<Unit>& units) const {
    const auto isWanted = [&](const Range& source) {
        const bool isTarget =
            std::ranges::any_of(change.targets, [&](const Range& target) { return target.meets(source); });
        return change.isAdding ? isInKind || isTarget : isInKind && !isTarget;
    };
    const std::string_view text = node.literal;
    const Range whole = rangeOf(node);
    if (!node.isVerbatim) {
        units.push_back({.source = whole,
                         .isWanted = isWanted(whole),
                         .isBlank = isBlankText(text),
                         .isPunctuation = false,
                         .literal = std::string(text)});
        return;
    }
    const std::size_t first = units.size();
    for (std::size_t offset = 0; offset < text.size();) {
        const DecodedCharacter next = decodeUtf8(text.data() + offset, static_cast<std::int64_t>(text.size() - offset));
        const auto length = static_cast<std::size_t>(next.bytes);
        const Range source{.start = whole.start + offset, .end = whole.start + offset + length};
        const Unit unit{.source = source,
                        .isWanted = isWanted(source),
                        .isBlank = markdown::isUnicodeSpace(next.character),
                        .isPunctuation = markdown::isPunctuation(next.character),
                        .literal = {}};
        if (units.size() > first && units.back().isWanted == unit.isWanted && units.back().isBlank == unit.isBlank &&
            units.back().isPunctuation == unit.isPunctuation) {
            units.back().source.end = source.end;
        } else {
            units.push_back(unit);
        }
        offset += length;
    }
}

// Takes note of each stretch that's to be marked. Blanks don't end one, but none starts or ends with them.
void MarkdownSpans::addRuns(const std::vector<Unit>& units, Change& change) const {
    const bool isCode = change.kind == NodeKind::CodeSpan;
    for (std::size_t first = 0; first < units.size(); ++first) {
        if (!units[first].isWanted || units[first].isBlank) {
            continue;
        }
        std::size_t last = first;
        for (std::size_t next = first + 1; next < units.size(); ++next) {
            if (units[next].isWanted && !units[next].isBlank) {
                last = next;
            } else if (!units[next].isBlank || (isCode && !units[next].isWanted)) {
                break;
            }
        }
        const std::size_t end = last;
        if (change.attempt.leavesOutPunctuation) {
            const auto isLeftOut = [&](std::size_t index) {
                return units[index].isPunctuation || units[index].isBlank;
            };
            std::size_t from = first;
            while (from < last && isLeftOut(from)) {
                ++from;
            }
            while (last > from && isLeftOut(last)) {
                --last;
            }
            first = from;
        }
        change.runs.push_back({.start = units[first].source.start, .end = units[last].source.end});
        if (isCode) {
            for (std::size_t index = first; index <= last; ++index) {
                const Unit& unit = units[index];
                if (!unit.literal.empty() && slice(unit.source) != unit.literal &&
                    unit.literal.find('\n') == std::string::npos) {
                    change.edits.push_back(
                        {.start = unit.source.start, .end = unit.source.end, .text = unit.literal, .isClosing = false});
                }
            }
        }
        first = end;
    }
}

void MarkdownSpans::addMarks(Change& change) const {
    // Those inside of others go too.
    std::vector<Span> old;
    for (const Span& span : change.spans) {
        reading_.tree.walk(span.id, [&](NodeId id, bool isEntering) {
            if (isEntering && reading_.tree[id].kind == change.kind) {
                old.push_back(spanOf(id));
            }
        });
    }
    std::vector<std::size_t> kept;
    for (const Range& run : change.runs) {
        const auto opened = std::ranges::find(old, run.start, [](const Span& span) { return span.inside.start; });
        const auto closed = std::ranges::find(old, run.end, [](const Span& span) { return span.inside.end; });
        std::string mark(markOf(change.kind, change.attempt.usesOtherMark));
        if (opened != old.end() && !change.attempt.usesOtherMark) {
            mark = slice({.start = opened->whole.start, .end = opened->inside.start});
        } else if (closed != old.end() && !change.attempt.usesOtherMark) {
            mark = slice({.start = closed->inside.end, .end = closed->whole.end});
        }
        const auto isKept = [&](const Range& written) { return slice(written) == mark; };
        if (opened != old.end() && isKept({.start = opened->whole.start, .end = opened->inside.start})) {
            kept.push_back(opened->whole.start);
        } else {
            change.edits.push_back({.start = run.start, .end = run.start, .text = mark, .isClosing = false});
        }
        if (closed != old.end() && isKept({.start = closed->inside.end, .end = closed->whole.end})) {
            kept.push_back(closed->inside.end);
        } else {
            change.edits.push_back({.start = run.end, .end = run.end, .text = mark, .isClosing = true});
        }
    }
    for (const Span& span : old) {
        for (const Range& written : {Range{.start = span.whole.start, .end = span.inside.start},
                                     Range{.start = span.inside.end, .end = span.whole.end}}) {
            if (std::ranges::find(kept, written.start) == kept.end()) {
                change.edits.push_back({.start = written.start, .end = written.end, .text = {}, .isClosing = false});
            }
        }
    }
}

void MarkdownSpans::addCodeMarks(Change& change) const {
    std::vector<Span> removed = change.spans;
    for (const Range& run : change.runs) {
        const auto same = std::ranges::find(removed, run, &Span::inside);
        if (same != removed.end()) {
            removed.erase(same);
            continue;
        }
        // As it is after the changes to what's inside, and with no marks from before.
        std::string inside;
        std::size_t from = run.start;
        const auto take = [&](std::size_t until) {
            inside += slice({.start = from, .end = until});
            from = until;
        };
        std::vector<MarkdownEdit> cuts;
        std::ranges::copy_if(change.edits, std::back_inserter(cuts), [&](const MarkdownEdit& edit) {
            return edit.start >= run.start && edit.end <= run.end && edit.start < edit.end;
        });
        for (const Span& span : change.spans) {
            cuts.push_back({.start = span.whole.start, .end = span.inside.start, .text = {}, .isClosing = false});
            cuts.push_back({.start = span.inside.end, .end = span.whole.end, .text = {}, .isClosing = false});
        }
        std::ranges::sort(cuts, {}, &MarkdownEdit::start);
        for (const MarkdownEdit& cut : cuts) {
            if (cut.start >= from && cut.end <= run.end) {
                take(cut.start);
                inside += cut.text;
                from = cut.end;
            }
        }
        take(run.end);
        std::size_t length = 1;
        while (inside.find(std::string(length, '`')) != std::string::npos && length <= longestRun(inside, '`')) {
            ++length;
        }
        const std::string mark(length, '`');
        const std::string pad = inside.starts_with('`') || inside.ends_with('`') ? " " : "";
        change.edits.push_back({.start = run.start, .end = run.start, .text = mark + pad, .isClosing = false});
        change.edits.push_back({.start = run.end, .end = run.end, .text = pad + mark, .isClosing = true});
    }
    for (const Span& span : removed) {
        change.edits.push_back({.start = span.whole.start, .end = span.inside.start, .text = {}, .isClosing = false});
        change.edits.push_back({.start = span.inside.end, .end = span.whole.end, .text = {}, .isClosing = false});
    }
}

// What was code can mean something once it isn't.
void MarkdownSpans::escapeCode(std::size_t block, Change& change) const {
    const auto escape = [&](std::size_t offset) {
        change.edits.push_back({.start = offset, .end = offset, .text = "\\", .isClosing = false});
    };
    for (const Span& span : change.spans) {
        const bool isAtStart = span.whole.start == reading_.blocks[block].text.start;
        const std::size_t first = isAtStart ? markToEscape(slice(span.inside)) : std::string_view::npos;
        for (std::size_t offset = span.inside.start; offset < span.inside.end; ++offset) {
            const bool isCode =
                std::ranges::any_of(change.runs, [&](const Range& run) { return run.contains(offset); });
            const bool isMark = std::string_view("\\`*_[]<>&~!").find(text_[offset]) != std::string_view::npos;
            if (!isCode && (isMark || (first != std::string_view::npos && offset == span.inside.start + first))) {
                escape(offset);
            }
        }
    }
}

bool MarkdownSpans::isAsMeant(std::size_t block, const Change& change, const Shown& after) const {
    const Shown before = reading_.shown(block);
    const std::uint32_t style = styleOf(change.kind);
    const bool isCode = change.kind == NodeKind::CodeSpan;
    // An address that's in code is no link.
    const std::uint32_t compared = isCode ? ~kLinkStyle : ~0U;
    std::vector<Range> unchanged;
    for (const Span& span : spansIn(block, change.kind)) {
        if (std::ranges::find(change.spans, span.id, &Span::id) == change.spans.end()) {
            unchanged.push_back(span.whole);
        }
    }
    const auto isIn = [](const std::vector<Range>& ranges, std::size_t source) {
        return std::ranges::any_of(ranges, [&](const Range& range) { return range.contains(source); });
    };
    std::size_t next = 0;
    const auto skipBlanks = [](const Shown& shown, std::size_t& index) {
        while (index < shown.text.size() && markdown::isSpace(shown.text[index])) {
            ++index;
        }
    };
    for (std::size_t index = 0; index < before.text.size(); ++index) {
        skipBlanks(before, index);
        skipBlanks(after, next);
        if (index >= before.text.size()) {
            break;
        }
        const std::size_t source = before.sources[index];
        const bool isMarked = isIn(change.runs, source) || isIn(unchanged, source);
        const std::uint32_t expected = isMarked ? before.styles[index] | style : before.styles[index] & ~style;
        if (next >= after.text.size() || after.text[next] != before.text[index] ||
            ((after.styles[next] ^ expected) & compared) != 0) {
            return false;
        }
        ++next;
    }
    skipBlanks(after, next);
    return next == after.text.size();
}

} // namespace transom
