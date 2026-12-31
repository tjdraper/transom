#pragma once

#include "HtmlTags.h"
#include "Tree.h"

#include <map>
#include <string_view>
#include <vector>

namespace transom::markdown {

// Reads the text of one block: its emphasis, links, code, and the rest. Each becomes a child of the block.
class InlineReader {
public:
    InlineReader(Tree& tree, NodeId block, const Extensions& extensions);

    void read();

private:
    // A run of `*`, `_`, or `~` that may start or end something.
    struct Mark {
        NodeId node = kNoNode;
        char character = 0;
        std::size_t count = 0;
        std::size_t originalCount = 0;
        bool canOpen = false;
        bool canClose = false;
        int previous = -1;
        int next = -1;
    };
    struct Bracket {
        NodeId node = kNoNode;
        int mark = -1;
        std::size_t textStart = 0;
        bool isImage = false;
        bool isActive = true;
        bool hasBracketAfter = false;
    };

    void readNext();
    void readText();
    void readNewline();
    void readBackslash();
    void readCode();
    void readMarks();
    void readEntity();
    void readAngle();
    void openBracket(bool isImage);
    void closeBracket();
    [[nodiscard]] bool closeFootnote(const Bracket& bracket);
    void finishLink(const Bracket& bracket, const std::string& address, const std::string& title);
    [[nodiscard]] bool readWebAddress();

    void matchMarks(int bottom);
    int matchPair(int opener, int closer);
    void removeMark(int index);
    // Makes links of the addresses in what's still plain text once all else has been read.
    void linkPlainText(NodeId parent);
    void linkAddresses(const std::vector<NodeId>& run);

    [[nodiscard]] char at(std::size_t offset) const { return offset < text_.size() ? text_[offset] : '\0'; }
    NodeId addText(std::size_t start, std::size_t end);
    NodeId addNode(NodeKind kind, std::size_t start, std::size_t end);
    NodeId addLink(NodeId node, std::string address);

    Tree& tree_;
    NodeId block_;
    Extensions extensions_;
    MappedText content_;
    std::string_view text_;
    std::size_t offset_ = 0;
    HtmlScanner html_;
    std::vector<Mark> marks_;
    int lastMark_ = -1;
    std::vector<Bracket> brackets_;
    // For each length of a run of backticks, one after which there are no more.
    std::map<std::size_t, std::size_t> noCode_;
};

} // namespace transom::markdown
