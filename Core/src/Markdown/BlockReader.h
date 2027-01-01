#pragma once

#include "Tree.h"

#include <array>
#include <cstddef>
#include <string_view>
#include <vector>

namespace transom::markdown {

// Finds the blocks of a text, line by line, as https://spec.commonmark.org/0.31.2/#appendix-a-parsing-strategy says.
class BlockReader {
public:
    BlockReader(std::string_view text, const Extensions& extensions) : text_(text), extensions_(extensions) {}

    Tree read();

private:
    enum class Continuing : std::uint8_t { Yes, No, LineDone };
    enum class Starting : std::uint8_t { None, Container, Leaf, LineDone };

    void readLine();
    void findNextNonspace();
    void advance(int count, bool countsColumns = false);
    void advanceToNonspace();
    void advanceToEnd() { offset_ = line_.size(); }
    [[nodiscard]] char at(std::size_t offset) const { return offset < line_.size() ? line_[offset] : '\0'; }
    [[nodiscard]] std::string_view rest() const { return line_.substr(nonspace_); }

    [[nodiscard]] Continuing continues(NodeId id);
    [[nodiscard]] Continuing continuesCode(const Node& block, NodeId id);
    [[nodiscard]] Continuing continuesItem(int needed, bool isEmpty);
    [[nodiscard]] Starting start(NodeId container);
    [[nodiscard]] Starting startHeading(NodeId container);
    [[nodiscard]] Starting startFence(NodeId container);
    [[nodiscard]] Starting startHtml(NodeId container);
    [[nodiscard]] bool hasHtmlEnd(int kind);
    [[nodiscard]] Starting startUnderlined(NodeId container);
    [[nodiscard]] Starting startRule(NodeId container);
    [[nodiscard]] Starting startFootnote(NodeId container);
    [[nodiscard]] Starting startItem(NodeId container);
    [[nodiscard]] Starting startTable(NodeId container);
    [[nodiscard]] bool readMarker(NodeId container, ListMarker& marker);
    [[nodiscard]] bool isLazy() const;
    void skipFrontMatter();

    NodeId addChild(NodeKind kind, std::size_t offset);
    NodeId addRow(NodeId table, const MappedText& line, bool isHeader);
    void addLine();
    // Whatever ends a line, as a newline.
    void addLineEnd(MappedText& content, std::int64_t end) const;
    void closeUnmatched();
    void finish(NodeId id, std::int64_t line);
    void finishParagraph(NodeId id);
    void finishCode(Node& block) const;
    void finishList(NodeId id);
    [[nodiscard]] bool isFollowedByBlank(NodeId block) const;
    void finishAll();
    void readTask(NodeId item);
    void readAlert(NodeId quote);
    [[nodiscard]] ByteOffset lineEnd(std::int64_t line) const;

    std::string_view text_;
    Extensions extensions_;
    Tree tree_;

    // The line being read, without its ending, and where that starts in the file.
    std::string_view line_;
    std::int64_t lineStart_ = 0;
    std::int64_t lineNumber_ = 0;
    struct Line {
        std::int64_t start = 0;
        std::int64_t end = 0;
    };
    std::vector<Line> lines_;
    // For each kind of HTML block, one past the line that ends one: 0 when that isn't known, and `npos` for none.
    std::array<std::size_t, 6> htmlEnds_{};

    NodeId tip_ = Tree::kRoot;
    NodeId oldTip_ = Tree::kRoot;
    NodeId lastMatched_ = Tree::kRoot;
    int depth_ = 0;
    std::size_t offset_ = 0;
    int column_ = 0;
    std::size_t nonspace_ = 0;
    int nonspaceColumn_ = 0;
    int indent_ = 0;
    bool isBlank_ = false;
    bool isAllClosed_ = true;
    bool isTabPartlyUsed_ = false;
};

} // namespace transom::markdown
