#include "MarkdownWritten.h"

#include <algorithm>
#include <utility>

namespace transom {

using markdown::WrittenBlock;

const WrittenBlock* MarkdownWritten::blockAt(ByteOffset place) const {
    const auto found = std::ranges::find_if(
        blocks_, [&](const WrittenBlock& block) { return block.source.start <= place && place <= block.source.end; });
    return found == blocks_.end() ? nullptr : &*found;
}

bool MarkdownWritten::isWithin(ByteRange range) const {
    if (const std::optional<ByteRange> around = settings(); around && range.start <= around->end) {
        return range.end <= around->end;
    }
    const WrittenBlock* const block = blockAt(range.start);
    return block != nullptr && range.end <= block->source.end;
}

bool MarkdownWritten::startsAt(ByteOffset place) const {
    return std::ranges::any_of(blocks_, [&](const WrittenBlock& block) { return block.source.start == place; });
}

bool MarkdownWritten::endsAt(ByteOffset place) const {
    return std::ranges::any_of(blocks_, [&](const WrittenBlock& block) { return block.source.end == place; });
}

bool MarkdownWritten::isInContainer(ByteOffset place) const {
    const WrittenBlock* const block = blockAt(place);
    return block != nullptr && !markdown::containersOf(tree_, block->container).empty();
}

std::string MarkdownWritten::prefixAt(ByteOffset place) const {
    const WrittenBlock* const block = blockAt(place);
    if (block == nullptr) {
        return {};
    }
    const Line line = lineAt(offsetOf(place));
    return prefixOf(line, inside(line, block->container));
}

// MARK: Return and Backspace

std::optional<FormattedMarkdown> MarkdownWritten::nextLine(ByteOffset place) const {
    if (const std::optional<ByteRange> around = settings(); around && place == around->end) {
        return withLineBelow(offsetOf(place), "");
    }
    const WrittenBlock* const block = blockAt(place);
    if (block == nullptr) {
        return std::nullopt;
    }
    if (place == block->source.start) {
        return withLineAbove(offsetOf(place));
    }
    const Line line = lineAt(offsetOf(place));
    const Place own = inside(line, block->container);
    const std::string prefix = prefixOf(line, own);
    if (std::ranges::find(block->ends, place) != block->ends.end()) {
        return withLineBelow(offsetOf(place), prefix);
    }
    if (prefix.empty()) {
        return std::nullopt;
    }
    const std::size_t text = std::min(text_.find_first_not_of(kSpaces, own.end), line.end);
    const std::string added =
        lineBreak_ + prefix + std::string(slice(own.end, std::clamp(offsetOf(place), own.end, text)));
    const std::size_t cursor = offsetOf(place) + added.size();
    return edited({{.range = {.start = place, .end = place}, .text = added}}, cursor, cursor);
}

std::optional<FormattedMarkdown> MarkdownWritten::joinedLine(ByteOffset place) const {
    const WrittenBlock* const block = blockAt(place);
    const Line line = lineAt(offsetOf(place));
    if (block == nullptr || offsetOf(block->source.start) >= line.start ||
        offsetOf(place) > inside(line, block->container).end || offsetOf(place) == line.start) {
        return std::nullopt;
    }
    const std::size_t above = lineBefore(line).value_or(line).end;
    return edited({{.range = bytes(above, offsetOf(place)), .text = {}}}, above, above);
}

// MARK: What has to stay

std::vector<std::string_view> MarkdownWritten::htmlWithout(const std::vector<TextChange>& changes) const {
    std::vector<std::string_view> found;
    for (const WrittenBlock& block : blocks_) {
        const bool isChanged = std::ranges::any_of(changes, [&](const TextChange& change) {
            return change.range.start <= block.source.end && block.source.start <= change.range.end;
        });
        const bool isHtml = block.hidden == PreviewHidden::None || block.hidden == PreviewHidden::Comment ||
                            block.hidden == PreviewHidden::Html;
        if (isHtml && !isChanged) {
            found.push_back(slice(offsetOf(block.source.start), offsetOf(block.source.end)));
        }
    }
    return found;
}

bool MarkdownWritten::keepsTheRest(const std::vector<TextChange>& changes) const {
    const std::vector<std::string_view> before = htmlWithout(changes);
    if (before.empty()) {
        return true;
    }
    const std::string text = applied(text_, changes);
    const std::vector<std::string_view> after = MarkdownWritten(text, usesTabs_, lineBreak_).htmlWithout({});
    // There can be more of them, where the change is.
    auto next = after.begin();
    for (const std::string_view html : before) {
        next = std::find(next, after.end(), html);
        if (next == after.end()) {
            return false;
        }
        ++next;
    }
    return true;
}

std::optional<ByteRange> MarkdownWritten::settings() const {
    const NodeId first = tree_[markdown::Tree::kRoot].firstChild;
    const bool isThere = first != markdown::kNoNode && tree_[first].kind == NodeKind::FrontMatter;
    return isThere ? std::optional(tree_[first].source) : std::nullopt;
}

bool MarkdownWritten::breaksSettings(ByteRange range, std::string_view with) const {
    const std::optional<ByteRange> around = settings();
    if (!around || range.start > around->end || (range.start == around->start && range.end >= around->end)) {
        return false;
    }
    const std::size_t firstEnd = lineAt(offsetOf(around->start)).end;
    const std::size_t last = lineAt(offsetOf(around->end)).start;
    const bool startsLine = with.starts_with('\n') || with.starts_with("\r\n");
    return offsetOf(range.start) < firstEnd || offsetOf(range.end) >= last ||
           (offsetOf(range.start) == firstEnd && !startsLine);
}

// MARK: Comments

bool isOverCommentEnd(std::string_view before, std::string_view after, std::string_view typed) {
    if (before.find("<!--") == std::string_view::npos) {
        return false;
    }
    return (typed == "-" && (after.starts_with("-->") || (after.starts_with("->") && before.ends_with('-')))) ||
           (typed == ">" && after.starts_with('>') && before.ends_with("--"));
}

bool startsComment(std::string_view before, std::string_view after, std::string_view typed) {
    const std::size_t start = std::min(before.find_first_not_of(" \t>"), before.size());
    return typed == "-" && before.substr(start) == "<!-" && after.find_first_not_of(" \t") == std::string_view::npos;
}

} // namespace transom
