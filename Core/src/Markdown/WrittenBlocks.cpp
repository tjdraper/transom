#include "WrittenBlocks.h"

#include "BlockReader.h"
#include "ContainerPlace.h"
#include "HtmlTags.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <map>
#include <set>
#include <string>
#include <utility>

namespace transom::markdown {

namespace {

constexpr std::string_view kBetweenBlocks = " \t>\r\n";

bool isVoidTag(std::string_view name) {
    constexpr std::array<std::string_view, 14> kNames = {"area",  "base", "br",   "col",   "embed",  "hr",    "img",
                                                         "input", "link", "meta", "param", "source", "track", "wbr"};
    return std::ranges::binary_search(kNames, name);
}

// Those that show nothing by themselves. Any other may, such as an item's bullet.
bool showsNothing(std::string_view name) {
    constexpr std::array<std::string_view, 24> kNames = {
        "a",   "abbr", "b", "bdo",     "cite", "code",    "del",   "div",    "em",   "figure", "i",   "ins",
        "kbd", "mark", "p", "picture", "s",    "section", "small", "source", "span", "strong", "sub", "sup"};
    return std::ranges::binary_search(kNames, name);
}

bool isBlankText(std::string_view text) {
    return text.find_first_not_of(" \t\r\n") == std::string_view::npos;
}

// Whether a paragraph is only tags that show nothing, such as `<a name="here"></a>`.
bool isOnlyTags(std::string_view text) {
    if (!text.starts_with('<')) {
        return false;
    }
    HtmlScanner scanner(text);
    for (std::size_t offset = 0; offset < text.size();) {
        const std::size_t length = text[offset] == '<' ? scanner.lengthAt(offset) : 0;
        const auto tag = length > 0 ? readTag(text.substr(offset, length)) : std::nullopt;
        if (length > 0 ? tag && !tag->isClosing && !showsNothing(tag->name) : !isBlankText(text.substr(offset, 1))) {
            return false;
        }
        offset += std::max<std::size_t>(length, 1);
    }
    return true;
}

class WrittenBlockFinder {
public:
    WrittenBlockFinder(std::string_view text, const Tree& tree) : text_(text), tree_(tree) {}

    std::vector<WrittenBlock> find(std::optional<ByteOffset> chosen) {
        visit(Tree::kRoot);
        for (const OutOfSight& definition : tree_.outOfSight) {
            if (definition.footnote != kNoNode) {
                visit(definition.footnote);
            }
        }
        addDefinitions();
        sort();
        joinHidden();
        if (chosen) {
            choose(*chosen);
        }
        return std::move(found_);
    }

private:
    struct Html {
        NodeId node = kNoNode;
        NodeId end = kNoNode;
        // How many of its tags have no end yet.
        int open = 0;
        bool isClosed = true;
        PreviewHidden hidden = PreviewHidden::None;
    };
    struct OpenTag {
        std::string name;
        std::size_t html = 0;
    };

    void visit(NodeId from) {
        tree_.walk(from, [&](NodeId id, bool isEntering) {
            const NodeKind kind = tree_[id].kind;
            const bool isContainer = kind == NodeKind::Document || kind == NodeKind::BlockQuote ||
                                     kind == NodeKind::Item || kind == NodeKind::Footnote;
            if (isEntering && isContainer) {
                addHtml(id);
            }
        });
    }

    // MARK: HTML

    // Each block of it, as far as the one that ends the last of its tags. One with a tag that nothing ends is only
    // itself, or typing `<div>` would take in the rest of the file.
    void addHtml(NodeId container) {
        std::vector<Html> all;
        std::vector<OpenTag> open;
        std::map<std::string, int, std::less<>> names;
        for (NodeId child = tree_[container].firstChild; child != kNoNode; child = tree_[child].next) {
            if (tree_[child].kind == NodeKind::HtmlBlock) {
                all.push_back({.node = child, .end = child});
                readTags(all, open, names);
            } else if (tree_[child].kind == NodeKind::Paragraph && hasOnlyTags(child)) {
                all.push_back({.node = child, .end = child, .hidden = PreviewHidden::Html});
            }
        }
        std::int64_t until = -1;
        for (const Html& html : all) {
            const Node& first = tree_[html.node];
            if (first.source.start.value < until) {
                continue;
            }
            const NodeId last = html.open == 0 ? html.end : html.node;
            const ByteRange source{.start = first.source.start, .end = tree_[last].source.end};
            until = source.end.value;
            const bool isHidden = html.hidden != PreviewHidden::None && allHidden(html.node, last);
            found_.push_back({.source = source,
                              .container = container,
                              .first = html.node,
                              .last = last,
                              .hidden = isHidden ? html.hidden : PreviewHidden::None,
                              .hiddenCount = isHidden ? 1 : 0,
                              .ends = {}});
            if (html.open == 0 && html.isClosed) {
                found_.back().ends.push_back(source.end);
            }
        }
    }

    // Going by what's in its lines, once that's read, which leaves nothing of its text.
    [[nodiscard]] bool hasOnlyTags(NodeId paragraph) const {
        const Node& node = tree_[paragraph];
        if (node.firstChild == kNoNode) {
            return isOnlyTags(node.content.text());
        }
        for (NodeId child = node.firstChild; child != kNoNode; child = tree_[child].next) {
            const Node& inside = tree_[child];
            const bool isBetween =
                inside.kind == NodeKind::SoftBreak || (inside.kind == NodeKind::Text && isBlankText(inside.literal));
            if (!isBetween && (inside.kind != NodeKind::Html || !isOnlyTags(inside.content.text()))) {
                return false;
            }
        }
        return true;
    }

    void readTags(std::vector<Html>& all, std::vector<OpenTag>& open, std::map<std::string, int, std::less<>>& names) {
        const std::size_t index = all.size() - 1;
        const Node& node = tree_[all[index].node];
        const std::string_view text = node.content.text();
        HtmlScanner scanner(text);
        bool isEmpty = true;
        bool hasTags = false;
        std::size_t start = 0;
        for (std::size_t offset = text.find('<'); offset != std::string_view::npos; offset = text.find('<', offset)) {
            const std::size_t length = scanner.lengthAt(offset);
            if (length == 0) {
                ++offset;
                continue;
            }
            const std::string_view written = text.substr(offset, length);
            isEmpty = isEmpty && isBlankText(text.substr(start, offset - start));
            offset += length;
            start = offset;
            const std::optional<HtmlTag> tag = readTag(written);
            if (!tag) {
                continue;
            }
            hasTags = true;
            isEmpty = isEmpty && (tag->isClosing || showsNothing(tag->name));
            if (tag->isClosing) {
                close(tag->name, all[index].node, all, open, names);
            } else if (!isVoidTag(tag->name) && !written.ends_with("/>")) {
                open.push_back({.name = tag->name, .html = index});
                ++names[tag->name];
                ++all[index].open;
            }
        }
        isEmpty = isEmpty && isBlankText(text.substr(start));
        if (isEmpty) {
            all[index].hidden = hasTags ? PreviewHidden::Html : PreviewHidden::Comment;
        }
        constexpr int kEndsAtBlank = 6;
        const std::size_t lastLine = text.find_last_of('\n') == std::string_view::npos ? 0 : text.rfind('\n') + 1;
        all[index].isClosed = node.htmlKind >= kEndsAtBlank || endsHtmlBlock(text.substr(lastLine), node.htmlKind);
    }

    static void close(const std::string& name, NodeId node, std::vector<Html>& all, std::vector<OpenTag>& open,
                      std::map<std::string, int, std::less<>>& names) {
        const auto found = names.find(name);
        if (found == names.end() || found->second == 0) {
            return;
        }
        for (bool isIt = false; !isIt; open.pop_back()) {
            const OpenTag& last = open.back();
            isIt = last.name == name;
            --names[last.name];
            Html& html = all[last.html];
            if (--html.open == 0) {
                html.end = node;
            }
        }
    }

    // Whether there's nothing to see of any of some blocks.
    [[nodiscard]] bool allHidden(NodeId first, NodeId last) const {
        for (NodeId id = first; id != last; id = tree_[id].next) {
            if (tree_[id].kind != NodeKind::HtmlBlock) {
                return false;
            }
        }
        // With more than one, what shows depends on all of them. That's only known once they're laid out.
        return first == last;
    }

    // MARK: Definitions

    void addDefinitions() {
        sort();
        const std::set<NodeId> used(tree_.usedFootnotes.begin(), tree_.usedFootnotes.end());
        for (const OutOfSight& definition : tree_.outOfSight) {
            if (definition.parent == kNoNode || used.contains(definition.footnote) || isInHtml(definition.source)) {
                continue;
            }
            const bool isFootnote = definition.footnote != kNoNode;
            added_.push_back({.source = definition.source,
                              .container = definition.parent,
                              .hidden = isFootnote ? PreviewHidden::Footnote : PreviewHidden::Links,
                              .hiddenCount = definition.count,
                              .ends = {}});
            if (isFootnote) {
                added_.back().ends.push_back(definition.source.end);
            }
        }
        found_.insert(found_.end(), added_.begin(), added_.end());
    }

    [[nodiscard]] bool isInHtml(ByteRange source) const {
        const auto after = std::ranges::upper_bound(found_, source.start, {},
                                                    [](const WrittenBlock& block) { return block.source.start; });
        return after != found_.begin() && source.end <= std::prev(after)->source.end;
    }

    void sort() {
        std::ranges::stable_sort(found_, [](const WrittenBlock& left, const WrittenBlock& right) {
            return left.source.start < right.source.start;
        });
    }

    void joinHidden() {
        std::vector<WrittenBlock> joined;
        for (const WrittenBlock& block : found_) {
            if (!joined.empty() && canJoin(joined.back(), block)) {
                WrittenBlock& last = joined.back();
                last.hidden = last.hidden == block.hidden ? last.hidden : PreviewHidden::Several;
                last.hiddenCount += block.hiddenCount;
                last.first = last.first == kNoNode ? block.first : last.first;
                last.last = block.last == kNoNode ? last.last : block.last;
                last.source.end = block.source.end;
                last.ends.insert(last.ends.end(), block.ends.begin(), block.ends.end());
                continue;
            }
            joined.push_back(block);
        }
        found_ = std::move(joined);
    }

    [[nodiscard]] bool canJoin(const WrittenBlock& above, const WrittenBlock& below) const {
        if (above.hidden == PreviewHidden::None || below.hidden == PreviewHidden::None ||
            above.container != below.container || below.source.start < above.source.end) {
            return false;
        }
        const auto start = static_cast<std::size_t>(above.source.end.value);
        const auto end = static_cast<std::size_t>(below.source.start.value);
        return text_.substr(start, end - start).find_first_not_of(kBetweenBlocks) == std::string_view::npos;
    }

    // MARK: A block that was chosen

    void choose(ByteOffset place) {
        const auto has = [&](ByteRange source) { return source.start <= place && place <= source.end; };
        NodeId chosen = kNoNode;
        NodeId container = Tree::kRoot;
        for (const OutOfSight& definition : tree_.outOfSight) {
            if (definition.footnote != kNoNode && has(tree_[definition.footnote].source)) {
                chosen = definition.footnote;
                container = kNoNode;
            }
        }
        for (NodeId child = tree_[Tree::kRoot].firstChild; child != kNoNode && chosen == kNoNode;
             child = tree_[child].next) {
            chosen = has(tree_[child].source) ? child : kNoNode;
        }
        // These show all that they're written with already.
        const bool isCode =
            chosen != kNoNode && (tree_[chosen].kind == NodeKind::FrontMatter ||
                                  (tree_[chosen].kind == NodeKind::CodeBlock && tree_[chosen].isFenced));
        const bool isWritten = std::ranges::any_of(found_, [&](const WrittenBlock& block) {
            return has(block.source) && (block.container == Tree::kRoot || chosen == kNoNode);
        });
        if (chosen == kNoNode || isCode || isWritten) {
            return;
        }
        ByteRange source = tree_[chosen].source;
        source.start = {
            static_cast<std::int64_t>(lineBoundsAt(text_, static_cast<std::size_t>(source.start.value)).start)};
        std::erase_if(found_, [&](const WrittenBlock& block) {
            return source.start <= block.source.start && block.source.end <= source.end;
        });
        found_.push_back(
            {.source = source, .container = container, .first = chosen, .last = chosen, .ends = {}, .isChosen = true});
        sort();
    }

    std::string_view text_;
    const Tree& tree_;
    std::vector<WrittenBlock> found_;
    std::vector<WrittenBlock> added_;
};

} // namespace

std::vector<WrittenBlock> writtenBlocks(std::string_view text, const Tree& tree, std::optional<ByteOffset> chosen) {
    return WrittenBlockFinder(text, tree).find(chosen);
}

bool isInWritten(std::string_view text, ByteOffset place) {
    const auto hiddenThere = [&](const Tree& tree) -> std::optional<PreviewHidden> {
        for (const WrittenBlock& block : writtenBlocks(text, tree)) {
            if (block.source.start < place && place < block.source.end) {
                return block.hidden;
            }
        }
        return std::nullopt;
    };
    const std::optional<PreviewHidden> hidden = hiddenThere(BlockReader(text, Extensions::forEditing()).read());
    // Only what's in the lines says whether anything refers to a footnote.
    const bool isMaybeUsed = hidden == PreviewHidden::Footnote || hidden == PreviewHidden::Several;
    return isMaybeUsed ? hiddenThere(readMarkdown(text, Extensions::forEditing())).has_value() : hidden.has_value();
}

MappedText codeOf(std::string_view text, const Tree& tree, const WrittenBlock& block) {
    MappedText code;
    const auto end = static_cast<std::size_t>(block.source.end.value);
    auto start = static_cast<std::size_t>(block.source.start.value);
    const bool isInside = block.container != kNoNode && !containersOf(tree, block.container).empty();
    const std::string_view all = text.substr(start, end - start);
    if (!isInside && all.find('\r') == std::string_view::npos) {
        code.append(all, block.source.start.value);
        return code;
    }
    while (true) {
        const LineBounds line = lineBoundsAt(text, start);
        const std::size_t lineEnd = std::min(line.end, end);
        code.append(text.substr(start, lineEnd - start), static_cast<std::int64_t>(start));
        const std::size_t newline = text.find('\n', line.end);
        if (lineEnd >= end || newline == std::string_view::npos || newline + 1 > end) {
            return code;
        }
        const LineBounds next = lineBoundsAt(text, newline + 1);
        start = isInside ? placeInside(text, tree, next, block.container).end : next.start;
        const bool isPlain = start == line.end + 1;
        const ByteRange between{.start = {static_cast<std::int64_t>(line.end)},
                                .end = {static_cast<std::int64_t>(start)}};
        if (isPlain) {
            code.append("\n", between.start.value);
        } else {
            code.appendInstead("\n", between);
        }
    }
}

} // namespace transom::markdown
