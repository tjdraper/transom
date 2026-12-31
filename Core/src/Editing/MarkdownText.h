#pragma once

#include "../Markdown/Tree.h"
#include "TransomCore/Document.h"
#include "TransomCore/Positions.h"

#include <cstddef>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

// A Markdown file's text with the blocks in it, and what its lines start with, for the commands that change those.
class MarkdownText {
public:
    // The changes are in order, and each counts in the text as it was.
    using Changes = std::vector<TextChange>;

protected:
    using NodeId = markdown::NodeId;
    using Node = markdown::Node;
    using NodeKind = markdown::NodeKind;

    static constexpr std::string_view kSpaces = " \t";
    static constexpr std::string_view kBeforeText = " \t>";
    static constexpr int kTab = 4;

    struct Line {
        std::size_t start = 0;
        // Before its line break.
        std::size_t end = 0;
        // Where the first thing is that isn't a space or a `>`.
        std::size_t text = 0;
    };

    MarkdownText(std::string_view text, bool usesTabs, std::string_view lineBreak);

    [[nodiscard]] static std::size_t offsetOf(ByteOffset offset) { return static_cast<std::size_t>(offset.value); }
    [[nodiscard]] static ByteRange bytes(std::size_t start, std::size_t end) {
        return {.start = {static_cast<std::int64_t>(start)}, .end = {static_cast<std::int64_t>(end)}};
    }
    [[nodiscard]] static std::string_view withoutEndSpaces(std::string_view text) {
        return text.substr(0, text.find_last_not_of(kSpaces) + 1);
    }
    [[nodiscard]] static int columnAfter(int column, char character) {
        return character == '\t' ? column + kTab - (column % kTab) : column + 1;
    }
    // How long a task's box is at the start of some text, with the spaces after it.
    [[nodiscard]] static std::size_t boxLength(std::string_view text);

    // Whether nothing's written from there to the end of the line.
    [[nodiscard]] bool isEmptyFrom(std::size_t offset, const Line& line) const;
    [[nodiscard]] Line lineAt(std::size_t offset) const;
    [[nodiscard]] std::optional<Line> lineBefore(const Line& line) const;
    [[nodiscard]] std::optional<Line> lineAfter(const Line& line) const;
    [[nodiscard]] std::string_view slice(std::size_t start, std::size_t end) const {
        return text_.substr(start, end - start);
    }
    [[nodiscard]] int column(std::size_t offset) const;
    [[nodiscard]] static std::size_t startOf(const Node& node) { return offsetOf(node.source.start); }
    [[nodiscard]] static std::size_t endOf(const Node& node) { return offsetOf(node.source.end); }
    [[nodiscard]] std::size_t markerEnd(const Node& item) const;
    // After an item's marker and its box.
    [[nodiscard]] std::size_t textStart(const Node& item) const;
    // What moves a line's text by some columns.
    [[nodiscard]] TextChange shifted(const Line& line, std::size_t text, std::size_t textEnd, int columns,
                                     std::string_view newText) const;
    // What goes in front of a line's text to keep it apart from a paragraph right above.
    [[nodiscard]] std::string gapAbove(const Line& line, std::size_t mark) const;

    std::string_view text_;
    bool usesTabs_;
    std::string lineBreak_;
    markdown::Tree tree_;
};

} // namespace transom
