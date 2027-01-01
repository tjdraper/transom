#include "Elements.h"

#include "Entities.h"
#include "Letters.h"
#include "TransomCore/MarkdownPreview.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <initializer_list>
#include <map>
#include <optional>
#include <utility>

namespace transom::markdown {

namespace {

// Past this, a tag only shows what's inside it.
constexpr std::size_t kDeepest = 100;

constexpr std::uint16_t style(PreviewStyle value) {
    return static_cast<std::uint16_t>(value);
}

struct TagInfo {
    std::string_view name;
    Tag tag = Tag::Inline;
    std::uint16_t styles = 0;
    int level = 0;
};

// In the order of their names.
constexpr std::array<TagInfo, 56> kTags = {{
    {"a", Tag::Link},
    {"b", Tag::Inline, style(PreviewStyle::Bold)},
    {"blockquote", Tag::Quote},
    {"br", Tag::Break},
    {"caption", Tag::Caption},
    {"cite", Tag::Inline, style(PreviewStyle::Italic)},
    {"code", Tag::Code, style(PreviewStyle::Code)},
    {"dd", Tag::Description},
    {"del", Tag::Inline, style(PreviewStyle::Strikethrough)},
    {"details", Tag::Details},
    {"dfn", Tag::Inline, style(PreviewStyle::Italic)},
    {"div", Tag::Group},
    {"dl", Tag::Descriptions},
    {"dt", Tag::Term, style(PreviewStyle::Bold)},
    {"em", Tag::Inline, style(PreviewStyle::Italic)},
    {"figcaption", Tag::Group},
    {"figure", Tag::Group},
    {"h1", Tag::Heading, 0, 1},
    {"h2", Tag::Heading, 0, 2},
    {"h3", Tag::Heading, 0, 3},
    {"h4", Tag::Heading, 0, 4},
    {"h5", Tag::Heading, 0, 5},
    {"h6", Tag::Heading, 0, 6},
    {"hr", Tag::Rule},
    {"i", Tag::Inline, style(PreviewStyle::Italic)},
    {"img", Tag::Image},
    {"ins", Tag::Inline, style(PreviewStyle::Underline)},
    {"kbd", Tag::Inline, style(PreviewStyle::Keyboard)},
    {"li", Tag::Item},
    {"mark", Tag::Inline, style(PreviewStyle::Mark)},
    {"ol", Tag::NumberedList},
    {"p", Tag::Paragraph},
    {"picture", Tag::Picture},
    {"pre", Tag::Preformatted},
    {"s", Tag::Inline, style(PreviewStyle::Strikethrough)},
    {"samp", Tag::Code, style(PreviewStyle::Code)},
    {"section", Tag::Group},
    {"small", Tag::Inline, style(PreviewStyle::Small)},
    {"source", Tag::Source},
    {"span", Tag::Inline},
    {"strike", Tag::Inline, style(PreviewStyle::Strikethrough)},
    {"strong", Tag::Inline, style(PreviewStyle::Bold)},
    {"sub", Tag::Inline, style(PreviewStyle::Subscript)},
    {"summary", Tag::Summary},
    {"sup", Tag::Inline, style(PreviewStyle::Superscript)},
    {"table", Tag::Table},
    {"tbody", Tag::TableSection},
    {"td", Tag::TableCell},
    {"tfoot", Tag::TableSection},
    {"th", Tag::TableCell},
    {"thead", Tag::TableSection},
    {"tr", Tag::TableRow},
    {"tt", Tag::Code, style(PreviewStyle::Code)},
    {"u", Tag::Inline, style(PreviewStyle::Underline)},
    {"ul", Tag::List},
    {"var", Tag::Inline, style(PreviewStyle::Italic)},
}};

const TagInfo* tagNamed(std::string_view name) {
    const auto* const found = std::ranges::lower_bound(kTags, name, {}, &TagInfo::name);
    return found != kTags.end() && found->name == name ? found : nullptr;
}

// Those that run something, load something, or take what's typed. They show as they're written.
bool isShownAsText(std::string_view name) {
    constexpr std::array<std::string_view, 16> kNames = {
        "button", "embed",     "form",   "iframe", "input", "noembed",  "noframes", "object",
        "option", "plaintext", "script", "select", "style", "textarea", "title",    "xmp"};
    return std::ranges::binary_search(kNames, name);
}

bool isVoid(Tag tag) {
    return tag == Tag::Break || tag == Tag::Rule || tag == Tag::Image || tag == Tag::Source;
}

class ElementBuilder {
public:
    explicit ElementBuilder(const Tree& tree) : tree_(tree) {
        elements_.emplace_back();
        open_.push_back(0);
    }

    ElementBuilder(const Tree& tree, std::string_view file, const std::vector<WrittenBlock>& written)
        : ElementBuilder(tree) {
        file_ = file;
        for (const WrittenBlock& block : written) {
            written_[block.container].blocks.push_back(&block);
        }
    }

    std::vector<Element> build() {
        add(Tree::kRoot);
        open_.resize(1);
        // For editing, each is where it's written.
        if (file_.empty() && !tree_.usedFootnotes.empty()) {
            open(Tag::Footnotes, "", {});
            for (const NodeId id : tree_.usedFootnotes) {
                addFootnote(id);
            }
        }
        return std::move(elements_);
    }

private:
    // MARK: Markdown

    void add(NodeId from) {
        tree_.walk(from, [&](NodeId id, bool isEntering) {
            const Node& node = tree_[id];
            if (isEntering) {
                startWritten(id);
            }
            if (node.kind == NodeKind::Image) {
                imageDepth_ += isEntering ? 1 : -1;
                if (isEntering && imageDepth_ == 1) {
                    HtmlTag tag{.name = "img", .isClosing = false, .attributes = {{"src", node.literal}}};
                    tag.attributes.emplace_back("alt", descriptionOf(id));
                    tag.attributes.emplace_back("title", node.title);
                    openNamed("img", node.source, std::move(tag));
                }
            } else if (imageDepth_ == 0) {
                if (!isEntering) {
                    addRest(id);
                }
                visit(id, isEntering);
            }
            if (!isEntering) {
                endWritten(id);
            }
        });
    }

    // MARK: What's edited as its code

    // Those of one block that holds others, and how many of them were added.
    struct WrittenInside {
        std::vector<const WrittenBlock*> blocks;
        std::size_t added = 0;
    };

    // What comes before a block, and what starts with it.
    void startWritten(NodeId id) {
        const auto inside = written_.find(tree_[id].parent);
        if (written_.empty() || inside == written_.end()) {
            return;
        }
        auto& [blocks, added] = inside->second;
        for (; added < blocks.size(); ++added) {
            const WrittenBlock& block = *blocks[added];
            if (block.first != id && block.source.start >= tree_[id].source.start) {
                return;
            }
            if (block.first != id && block.first != kNoNode) {
                return;
            }
            openWritten(block);
            if (block.first == id) {
                ++added;
                openWritten_.emplace_back(block.last, open_.size());
                return;
            }
            open_.pop_back();
        }
    }

    void endWritten(NodeId id) {
        if (!openWritten_.empty() && openWritten_.back().first == id) {
            open_.resize(openWritten_.back().second - 1);
            openWritten_.pop_back();
        }
    }

    // What's after all else in a quote, an item, a footnote, or the file.
    void addRest(NodeId container) {
        const auto inside = written_.find(container);
        if (written_.empty() || inside == written_.end()) {
            return;
        }
        auto& [blocks, added] = inside->second;
        for (; added < blocks.size(); ++added) {
            openWritten(*blocks[added]);
            open_.pop_back();
        }
    }

    void openWritten(const WrittenBlock& block) {
        prepare(Tag::Written);
        Element& element = elements_[static_cast<std::size_t>(open(Tag::Written, "", block.source))];
        element.hidden = block.hidden;
        element.level = block.hiddenCount;
        element.isChosen = block.isChosen;
        open(Tag::WrittenCode, "", block.source);
        addPieces(codeOf(file_, tree_, block));
        open_.pop_back();
    }

    [[nodiscard]] std::string descriptionOf(NodeId image) const {
        std::string text;
        tree_.walk(image, [&](NodeId id, bool isEntering) {
            const Node& node = tree_[id];
            if (isEntering && node.kind == NodeKind::Text) {
                text += node.literal;
            } else if (isEntering && node.kind == NodeKind::CodeSpan) {
                text += node.content.text();
            } else if (isEntering && (node.kind == NodeKind::SoftBreak || node.kind == NodeKind::HardBreak)) {
                text += ' ';
            }
        });
        return text;
    }

    void visit(NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        const std::string_view name = tagOf(node);
        if (!name.empty()) {
            if (isEntering) {
                openNode(id, name);
            } else {
                if (node.kind == NodeKind::Paragraph && node.next == kNoNode && node.parent != kNoNode &&
                    tree_[node.parent].kind == NodeKind::Footnote) {
                    addWaysBack(tree_[node.parent]);
                }
                close(name, node.source.end);
            }
            return;
        }
        if (!isEntering) {
            if (node.kind == NodeKind::Footnote) {
                if (node.firstChild == kNoNode) {
                    addWaysBack(node);
                }
                closeFootnote();
            }
            return;
        }
        switch (node.kind) {
        case NodeKind::Footnote:
            openFootnote(node);
            break;
        case NodeKind::Text:
            addText(node.literal, node.source, node.isVerbatim);
            break;
        case NodeKind::SoftBreak:
            addText("\n", node.source, false);
            break;
        case NodeKind::HardBreak:
            openNamed("br", node.source, {});
            break;
        case NodeKind::Html:
            origin_ = Origin::HtmlInText;
            addHtml(node.content);
            origin_ = Origin::Markdown;
            break;
        case NodeKind::HtmlBlock:
            origin_ = Origin::HtmlBlock;
            addHtml(node.content);
            // It keeps what follows off its last line, inside a `<pre>`.
            addText("\n", {.start = node.source.end, .end = node.source.end}, false);
            origin_ = Origin::Markdown;
            break;
        case NodeKind::FootnoteReference:
            addReference(node);
            break;
        case NodeKind::FrontMatter:
            open(Tag::FrontMatter, "", node.source);
            addPieces(node.content);
            open_.pop_back();
            break;
        default:
            break;
        }
    }

    // The tag that a node is the same as, or nothing.
    [[nodiscard]] std::string_view tagOf(const Node& node) const {
        constexpr std::array<std::string_view, 6> kHeadings = {"h1", "h2", "h3", "h4", "h5", "h6"};
        switch (node.kind) {
        case NodeKind::BlockQuote:
            return "blockquote";
        case NodeKind::List:
            return node.marker.isOrdered ? "ol" : "ul";
        case NodeKind::Item:
            return "li";
        case NodeKind::Paragraph:
            return isTight(node) ? "" : "p";
        case NodeKind::Heading:
            return kHeadings.at(static_cast<std::size_t>(node.level) - 1);
        case NodeKind::CodeBlock:
            return "pre";
        case NodeKind::Rule:
            return "hr";
        case NodeKind::Table:
            return "table";
        case NodeKind::TableRow:
            return "tr";
        case NodeKind::TableCell:
            return node.isHeader ? "th" : "td";
        case NodeKind::CodeSpan:
            return "code";
        case NodeKind::Emphasis:
            return "em";
        case NodeKind::Strong:
            return "strong";
        case NodeKind::Strikethrough:
            return "del";
        case NodeKind::Link:
            return "a";
        default:
            return "";
        }
    }

    [[nodiscard]] bool isTight(const Node& paragraph) const {
        const NodeId item = paragraph.parent;
        const NodeId list = item == kNoNode ? kNoNode : tree_[item].parent;
        return list != kNoNode && tree_[list].kind == NodeKind::List && tree_[list].isTight;
    }

    void openNode(NodeId id, std::string_view name) {
        const Node& node = tree_[id];
        HtmlTag tag{.name = std::string(name), .isClosing = false, .attributes = {}};
        if (node.kind == NodeKind::Link) {
            tag.attributes = {{"href", node.literal}, {"title", node.title}};
        } else if (node.kind == NodeKind::List && node.marker.isOrdered) {
            tag.attributes = {{"start", std::to_string(node.marker.start)}};
        } else if (node.kind == NodeKind::CodeBlock) {
            tag.attributes = {{"lang", node.literal.substr(0, node.literal.find_first_of(" \t{,"))}};
        } else if (node.kind == NodeKind::TableCell && node.alignment != CellAlignment::None) {
            constexpr std::array<std::string_view, 4> kNames = {"", "left", "center", "right"};
            tag.attributes = {{"align", std::string(kNames.at(static_cast<std::size_t>(node.alignment)))}};
        }
        const std::int32_t index = openNamed(name, node.source, std::move(tag));
        if (index < 0) {
            return;
        }
        Element& element = elements_[static_cast<std::size_t>(index)];
        if (!node.alert.empty()) {
            element.tag = Tag::Alert;
            element.text = node.alert;
        }
        element.task = node.task;
        element.taskSource = node.taskSource;
        if (node.kind == NodeKind::CodeBlock || node.kind == NodeKind::CodeSpan) {
            addPieces(node.content);
        }
    }

    // As the link that GitHub has for it.
    void addReference(const Node& node) {
        const std::string label = node.label;
        HtmlTag tag{.name = "a", .isClosing = false, .attributes = {{"href", "#fn-" + label}}};
        tag.attributes.emplace_back(
            "id", "fnref-" + label + (node.referenceNumber > 1 ? "-" + std::to_string(node.referenceNumber) : ""));
        openNamed("sup", node.source, {});
        openNamed("a", node.source, std::move(tag));
        addText(std::to_string(node.number), node.source, false);
        close("a", node.source.end);
        close("sup", node.source.end);
    }

    void openFootnote(const Node& note) {
        HtmlTag tag{.name = "", .isClosing = false, .attributes = {{"id", "fn-" + note.label}}};
        const std::int32_t element = open(Tag::Footnote, "", note.source, std::move(tag));
        elements_[static_cast<std::size_t>(element)].level = note.number;
    }

    void closeFootnote() {
        while (open_.size() > 1) {
            const bool isIt = opened(open_.size() - 1).tag == Tag::Footnote;
            open_.pop_back();
            if (isIt) {
                return;
            }
        }
    }

    void addWaysBack(const Node& note) {
        const ByteRange end{.start = note.source.end, .end = note.source.end};
        for (int index = 1; index <= note.referenceNumber; ++index) {
            const std::string suffix = index > 1 ? "-" + std::to_string(index) : "";
            addText(" ", end, false);
            openNamed("a", end,
                      {.name = "a", .isClosing = false, .attributes = {{"href", "#fnref-" + note.label + suffix}}});
            // Written this way, it's never an emoji.
            addText("↩\uFE0E", end, false);
            close("a", end.end);
        }
    }

    void addFootnote(NodeId id) {
        const Node& note = tree_[id];
        openFootnote(note);
        const std::size_t depth = open_.size();
        for (NodeId child = note.firstChild; child != kNoNode; child = tree_[child].next) {
            // The ways back are part of the last paragraph.
            const bool isLast = tree_[child].next == kNoNode && tree_[child].kind == NodeKind::Paragraph;
            if (isLast) {
                openNamed("p", tree_[child].source, {});
                for (NodeId inside = tree_[child].firstChild; inside != kNoNode; inside = tree_[inside].next) {
                    add(inside);
                }
            } else {
                add(child);
            }
        }
        addWaysBack(note);
        open_.resize(std::min(open_.size(), depth - 1));
    }

    // MARK: HTML

    void addHtml(const MappedText& html) {
        const std::string_view text = html.text();
        HtmlScanner scanner(text);
        std::size_t start = 0;
        std::size_t offset = 0;
        while ((offset = text.find('<', offset)) != std::string_view::npos) {
            const std::size_t length = scanner.lengthAt(offset);
            if (length == 0) {
                ++offset;
                continue;
            }
            const std::optional<HtmlTag> tag = readTag(text.substr(offset, length));
            if (tag && isShownAsText(tag->name)) {
                offset += length;
                continue;
            }
            addHtmlText(html, start, offset);
            const std::size_t count = elements_.size();
            const std::int32_t around = open_.back();
            if (tag) {
                takeTag(*tag, html.source(offset, offset + length));
            }
            if (!file_.empty() && origin_ == Origin::HtmlInText && elements_.size() == count &&
                open_.back() == around) {
                // For editing, a comment or a tag that does nothing has a place in its paragraph too.
                Element unseen;
                unseen.tag = Tag::Inline;
                unseen.source = html.source(offset, offset + length);
                append(std::move(unseen));
            }
            offset += length;
            start = offset;
        }
        addHtmlText(html, start, text.size());
    }

    void takeTag(const HtmlTag& tag, ByteRange source) {
        if (tag.isClosing) {
            close(tag.name, source.end);
        } else {
            openNamed(tag.name, source, tag);
        }
    }

    void addHtmlText(const MappedText& html, std::size_t start, std::size_t end) {
        const std::string_view text = html.text();
        while (start < end) {
            const std::size_t sign = std::min(text.find('&', start), end);
            for (const MappedText::Piece& piece : html.pieces(start, sign)) {
                addText(piece.text, piece.source, piece.isVerbatim);
            }
            if (sign == end) {
                return;
            }
            const auto entity = entityAt(text.substr(sign, end - sign));
            const std::size_t length = entity ? entity->length : 1;
            addText(entity ? std::string_view(entity->text) : "&", html.source(sign, sign + length), !entity);
            start = sign + length;
        }
    }

    // MARK: Elements

    void addPieces(const MappedText& text) {
        for (const MappedText::Piece& piece : text.pieces(0, text.size())) {
            addText(piece.text, piece.source, piece.isVerbatim);
        }
    }

    std::int32_t append(Element element) {
        const std::int32_t parent = open_.back();
        const auto index = static_cast<std::int32_t>(elements_.size());
        element.parent = parent;
        element.origin = origin_;
        elements_.push_back(std::move(element));
        Element& above = elements_[static_cast<std::size_t>(parent)];
        if (above.lastChild < 0) {
            above.firstChild = index;
        } else {
            elements_[static_cast<std::size_t>(above.lastChild)].next = index;
        }
        above.lastChild = index;
        return index;
    }

    void addText(std::string_view text, ByteRange source, bool isVerbatim) {
        if (text.empty()) {
            return;
        }
        Element element;
        element.tag = Tag::Text;
        element.text = text;
        element.source = source;
        element.isVerbatim = isVerbatim;
        append(std::move(element));
    }

    [[nodiscard]] const Element& opened(std::size_t depth) const {
        return elements_[static_cast<std::size_t>(open_[depth])];
    }

    // How deep the innermost open one of some tags is, unless one of `limits` is inside it. 0 for none.
    [[nodiscard]] std::size_t find(std::initializer_list<Tag> tags, std::initializer_list<Tag> limits) const {
        const auto has = [](std::initializer_list<Tag> list, Tag tag) {
            return std::ranges::find(list, tag) != list.end();
        };
        for (std::size_t depth = open_.size() - 1; depth > 0; --depth) {
            const Tag tag = opened(depth).tag;
            if (tag == Tag::Written) {
                return 0;
            }
            if (has(tags, tag)) {
                return depth;
            }
            if (has(limits, tag)) {
                return 0;
            }
        }
        return 0;
    }

    void closeInnermost(std::initializer_list<Tag> tags, std::initializer_list<Tag> limits) {
        if (const std::size_t depth = find(tags, limits); depth > 0) {
            open_.resize(depth);
        }
    }

    // Closes what a tag can't be inside of, and opens what it can't be without. False when it has no place here.
    bool prepare(Tag tag) {
        switch (tag) {
        case Tag::Item:
            closeInnermost({Tag::Item}, {Tag::List, Tag::NumberedList, Tag::TableCell, Tag::Quote, Tag::Details});
            break;
        case Tag::Term:
        case Tag::Description:
            closeInnermost({Tag::Term, Tag::Description}, {Tag::Descriptions, Tag::TableCell, Tag::Quote});
            break;
        case Tag::Heading:
            if (opened(open_.size() - 1).tag == Tag::Heading) {
                open_.pop_back();
            }
            break;
        case Tag::Link:
            closeInnermost({Tag::Link}, {Tag::TableCell});
            break;
        case Tag::Caption:
        case Tag::TableSection: {
            const std::size_t table = find({Tag::Table}, {});
            open_.resize(table > 0 ? table + 1 : open_.size());
            return table > 0;
        }
        case Tag::TableRow: {
            const std::size_t section = find({Tag::TableSection, Tag::Table}, {});
            open_.resize(section > 0 ? section + 1 : open_.size());
            return section > 0;
        }
        case Tag::TableCell: {
            if (find({Tag::Table}, {}) == 0) {
                return false;
            }
            if (find({Tag::TableRow}, {Tag::Table}) == 0) {
                prepare(Tag::TableRow);
                open(Tag::TableRow, "tr", {});
            }
            open_.resize(find({Tag::TableRow}, {}) + 1);
            break;
        }
        default:
            break;
        }
        if (isBlock(tag) && tag != Tag::TableCell) {
            closeInnermost({Tag::Paragraph}, {Tag::TableCell, Tag::Table, Tag::Caption});
        }
        return true;
    }

    std::int32_t openNamed(std::string_view name, ByteRange source, HtmlTag html) {
        const TagInfo* const info = tagNamed(name);
        if (info == nullptr || open_.size() > kDeepest || !prepare(info->tag)) {
            return -1;
        }
        const std::int32_t index = open(info->tag, name, source, std::move(html));
        Element& element = elements_[static_cast<std::size_t>(index)];
        element.styles = info->styles;
        element.level = info->level;
        element.isHeader = name == "th";
        if (isVoid(info->tag)) {
            open_.pop_back();
        }
        return index;
    }

    std::int32_t open(Tag tag, std::string_view name, ByteRange source, HtmlTag html = {}) {
        Element element;
        element.tag = tag;
        element.source = source;
        element.html = std::move(html);
        element.html.name = name;
        const std::int32_t index = append(std::move(element));
        open_.push_back(index);
        return index;
    }

    void close(std::string_view name, ByteOffset end) {
        const TagInfo* const info = tagNamed(name);
        if (info == nullptr || isVoid(info->tag)) {
            return;
        }
        for (std::size_t depth = open_.size() - 1; depth > 0; --depth) {
            Element& element = elements_[static_cast<std::size_t>(open_[depth])];
            if (element.tag == Tag::Written) {
                return;
            }
            // Any heading's end is the end of the one there is.
            const bool isIt = info->tag == Tag::Heading ? element.tag == Tag::Heading : element.html.name == name;
            if (isIt) {
                element.source.end = std::max(element.source.end, end);
                // One that only styles its text can end before a block that's inside it.
                const bool hasBlockInside = !isBlock(info->tag) && hasBlockAbove(depth);
                if (hasBlockInside) {
                    open_.erase(open_.begin() + static_cast<std::ptrdiff_t>(depth));
                } else {
                    open_.resize(depth);
                }
                return;
            }
            const bool isInTable = info->tag == Tag::Table || info->tag == Tag::TableRow ||
                                   info->tag == Tag::TableSection || info->tag == Tag::TableCell;
            if (element.tag == Tag::Table || (element.tag == Tag::TableCell && !isInTable)) {
                return;
            }
        }
    }

    [[nodiscard]] bool hasBlockAbove(std::size_t depth) const {
        for (std::size_t above = depth + 1; above < open_.size(); ++above) {
            if (isBlock(opened(above).tag)) {
                return true;
            }
        }
        return false;
    }

    const Tree& tree_;
    std::vector<Element> elements_;
    // From the root to the innermost.
    std::vector<std::int32_t> open_;
    int imageDepth_ = 0;
    std::string_view file_;
    std::map<NodeId, WrittenInside> written_;
    // Those that are open, by the last block in each, with how deep they are.
    std::vector<std::pair<NodeId, std::size_t>> openWritten_;
    Origin origin_ = Origin::Markdown;
};

} // namespace

bool isBlock(Tag tag) {
    switch (tag) {
    case Tag::Text:
    case Tag::Link:
    case Tag::Break:
    case Tag::Code:
    case Tag::Image:
    case Tag::Picture:
    case Tag::Inline:
    case Tag::Source:
        return false;
    default:
        return true;
    }
}

std::vector<Element> elementsOf(const Tree& tree) {
    return ElementBuilder(tree).build();
}

std::vector<Element> elementsOf(const Tree& tree, std::string_view text, const std::vector<WrittenBlock>& written) {
    return ElementBuilder(tree, text, written).build();
}

} // namespace transom::markdown
