#pragma once

#include "MappedText.h"
#include "TransomCore/Positions.h"

#include <cstdint>
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace transom::markdown {

// Beyond CommonMark, and all on for a file that's previewed. CommonMark's own examples are read without them.
struct Extensions {
    bool tables = true;
    bool strikethrough = true;
    bool autolinks = true;
    bool taskLists = true;
    bool footnotes = true;
    bool alerts = true;
    bool frontMatter = true;
    // A block such as a comment that nothing ends would take in the rest of the file, as soon as `<!--` is typed. For
    // editing, it ends at the first empty line instead. And settings stay that while their first line is typed.
    bool isEditing = false;
    static Extensions none() { return {false, false, false, false, false, false, false, false}; }
    static Extensions forEditing() {
        Extensions extensions;
        extensions.isEditing = true;
        return extensions;
    }
};

enum class NodeKind : std::uint8_t {
    Document,
    BlockQuote,
    List,
    Item,
    Footnote,
    Paragraph,
    Heading,
    CodeBlock,
    HtmlBlock,
    Rule,
    Table,
    TableRow,
    TableCell,
    FrontMatter,
    Text,
    SoftBreak,
    HardBreak,
    CodeSpan,
    Html,
    Emphasis,
    Strong,
    Strikethrough,
    Link,
    Image,
    FootnoteReference,
};

enum class TaskState : std::uint8_t { None, Open, Done };
enum class CellAlignment : std::uint8_t { None, Left, Center, Right };

using NodeId = std::int32_t;
constexpr NodeId kNoNode = -1;

struct ListMarker {
    bool isOrdered = false;
    char character = 0;
    int start = 0;
    // From the start of the marker's line to it, and from there to the item's text.
    int markerOffset = 0;
    int padding = 0;
};

struct Node {
    ByteRange source;
    // The text of a paragraph, heading, cell, code, or HTML.
    MappedText content;
    // An inline text's own, a link's address, and a code block's info. `isVerbatim` when it's just as in the file.
    std::string literal;
    std::string title;
    // Such as `note`, for a quote that is one.
    std::string alert;
    // Of a footnote or a reference to one, by how it's written.
    std::string label;
    // Of a table.
    std::vector<CellAlignment> columns;
    ByteRange taskSource;

    // Only while its blocks are being read, as are those at the end.
    std::int64_t firstLine = 0;
    std::int64_t lastLine = 0;

    NodeId parent = kNoNode;
    NodeId firstChild = kNoNode;
    NodeId lastChild = kNoNode;
    NodeId previous = kNoNode;
    NodeId next = kNoNode;
    ListMarker marker;
    // Of a heading, from 1 to 6.
    int level = 0;
    int number = 0;
    int referenceNumber = 0;
    NodeKind kind = NodeKind::Document;
    TaskState task = TaskState::None;
    CellAlignment alignment = CellAlignment::None;
    bool isVerbatim = true;
    bool isTight = true;
    bool isHeader = false;

    bool isOpen = true;
    bool isFenced = false;
    char fence = 0;
    int fenceLength = 0;
    int fenceOffset = 0;
    int htmlKind = 0;
};

struct Reference {
    std::string address;
    std::string title;
};

// Something that's written in a block and doesn't show there: where links go, or a footnote.
struct OutOfSight {
    NodeId parent = kNoNode;
    ByteRange source;
    // How many links' addresses there are, one after another.
    int count = 1;
    // The footnote it is, or none.
    NodeId footnote = kNoNode;
};

// What a Markdown text says. Its nodes are kept by number, so that one nested any number of times can be read and
// let go of without running out of stack.
class Tree {
public:
    Tree() { nodes_.emplace_back(); }

    [[nodiscard]] Node& operator[](NodeId id) { return nodes_[static_cast<std::size_t>(id)]; }
    [[nodiscard]] const Node& operator[](NodeId id) const { return nodes_[static_cast<std::size_t>(id)]; }
    static constexpr NodeId kRoot = 0;

    NodeId add(NodeKind kind);
    void append(NodeId parent, NodeId child);
    void insertAfter(NodeId before, NodeId added);
    void remove(NodeId id);
    // Puts the footnotes that something refers to back where they're written.
    void putFootnotesBack();
    [[nodiscard]] std::size_t count() const { return nodes_.size(); }

    // Calls `visit(node, isEntering)` for all of it, in order, with each node with children visited again after them.
    template <typename Visit> void walk(NodeId from, const Visit& visit) const {
        NodeId node = from;
        while (true) {
            visit(node, true);
            if ((*this)[node].firstChild != kNoNode) {
                node = (*this)[node].firstChild;
                continue;
            }
            visit(node, false);
            while (node != from && (*this)[node].next == kNoNode) {
                node = (*this)[node].parent;
                visit(node, false);
            }
            if (node == from) {
                return;
            }
            node = (*this)[node].next;
        }
    }

    std::map<std::string, Reference, std::less<>> references;
    // Each footnote by its label, and those that are referred to, in that order.
    std::map<std::string, NodeId, std::less<>> footnotes;
    std::vector<NodeId> usedFootnotes;
    std::vector<OutOfSight> outOfSight;

private:
    std::vector<Node> nodes_;
};

Tree readMarkdown(std::string_view text, const Extensions& extensions = {});

} // namespace transom::markdown
