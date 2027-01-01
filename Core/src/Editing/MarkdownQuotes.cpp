#include "MarkdownQuotes.h"

#include "../Markdown/InlineReader.h"
#include "../Markdown/Letters.h"

#include <algorithm>
#include <array>
#include <vector>

namespace transom {

using markdown::kNoNode;

bool MarkdownQuotes::isInUnfinished(std::string_view before) {
    const std::size_t tag = before.rfind('<');
    const bool isInTag = tag != std::string_view::npos && before.find('>', tag) == std::string_view::npos &&
                         tag + 1 < before.size() && (markdown::isLetter(before[tag + 1]) || before[tag + 1] == '/');
    const std::size_t link = before.rfind("](");
    const bool isInLink = link != std::string_view::npos && before.find(')', link) == std::string_view::npos;
    // Where a link goes, as in `[name]: address "title"`.
    const std::size_t start = std::min(before.find_first_not_of(kBeforeText), before.size());
    const std::string_view line = before.substr(start);
    const std::size_t colon = line.find("]:");
    const bool isDefinition =
        line.starts_with('[') && !line.starts_with("[^") && colon != std::string_view::npos && line.find(']') == colon;
    const bool isInCode = std::ranges::count(before, '`') % 2 == 1;
    // A curly quote would be taken for a part of an address that it comes right after.
    const std::string_view word = before.substr(before.find_last_of(" \t(<") + 1);
    const bool isInAddress = word.find("://") != std::string_view::npos || word.starts_with("www.");
    return isInTag || isInLink || isDefinition || isInCode || isInAddress;
}

bool MarkdownQuotes::isInText(std::size_t place) {
    const auto isAround = [&](const Node& node) { return startOf(node) <= place && place < endOf(node); };
    NodeId block = kNoNode;
    visitAll([&](NodeId id) {
        const NodeKind kind = tree_[id].kind;
        const bool hasText = kind == NodeKind::Paragraph || kind == NodeKind::Heading || kind == NodeKind::TableCell;
        block = hasText && isAround(tree_[id]) ? id : block;
    });
    if (block == kNoNode) {
        return false;
    }
    markdown::InlineReader(tree_, block, {}).read();
    bool isText = false;
    tree_.walk(block, [&](NodeId id, bool isEntering) {
        isText = isText || (isEntering && tree_[id].kind == NodeKind::Text && isAround(tree_[id]));
    });
    return isText;
}

// Whether a word comes after it, going by what's before. Marks such as `**` are no part of the text.
bool MarkdownQuotes::isOpening(std::string_view before) {
    before = before.substr(0, before.find_last_not_of("*_~") + 1);
    if (before.empty() || std::string_view(" \t([{|/-").find(before.back()) != std::string_view::npos) {
        return true;
    }
    constexpr std::array<std::string_view, 6> kBefore = {"—", "–", "“", "‘", "\u00A0", "¿"};
    return std::ranges::any_of(kBefore, [&](std::string_view each) { return before.ends_with(each); });
}

std::string_view MarkdownQuotes::curled(ByteOffset place) {
    const std::size_t offset = offsetOf(place);
    const char quote = offset < text_.size() ? text_[offset] : '\0';
    const std::string_view before = slice(lineAt(offset).start, offset);
    const std::size_t slashes = before.size() - (before.find_last_not_of('\\') + 1);
    if ((quote != '"' && quote != '\'') || slashes % 2 == 1 || isInUnfinished(before) || !isInText(offset)) {
        return {};
    }
    if (quote == '"') {
        return isOpening(before) ? "“" : "”";
    }
    return isOpening(before) ? "‘" : "’";
}

} // namespace transom
