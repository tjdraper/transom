#pragma once

#include "../Markdown/TypingPlace.h"
#include "MarkdownEdits.h"
#include "MarkdownText.h"
#include "TransomCore/MarkdownFormat.h"

#include <cstddef>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace transom {

// Makes headings, lists, quotes, and blocks of code of the lines with a selection in them, or plain text again. Only
// those lines change, and the ones that have to for what's around them to stay as it is.
class MarkdownBlockFormat : public MarkdownText {
public:
    MarkdownBlockFormat(std::string_view text, const std::vector<Selection>& selections, bool usesTabs,
                        std::string_view lineBreak);

    // Nothing when there's nothing there that it can be done to.
    [[nodiscard]] static std::optional<FormattedMarkdown> formatted(std::string_view text,
                                                                    const std::vector<Selection>& selections,
                                                                    MarkdownFormat format, bool usesTabs,
                                                                    std::string_view lineBreak);

private:
    using Edits = std::vector<MarkdownEdit>;

    // Where the text of a quote or an item starts in a line. A tab can go past that, and is then replaced.
    struct Place {
        std::size_t start = 0;
        std::size_t end = 0;
        std::string before;
        std::string after;
    };
    // Neighbors in one quote, item, or list.
    struct Extent {
        NodeId container = markdown::kNoNode;
        NodeId first = markdown::kNoNode;
        NodeId last = markdown::kNoNode;
    };
    struct Marker {
        int number = 0;
        char character = 0;
    };
    struct ListTarget {
        NodeId id = markdown::kNoNode;
        bool isItem = false;
    };
    // How far lines move, by where they start and how many quotes they're in.
    using Shifts = std::map<std::pair<std::size_t, int>, int>;
    struct ListEdits {
        MarkdownFormat format = MarkdownFormat::BulletedList;
        Edits edits;
        Shifts shifts;
        // The markers that were given out.
        std::map<NodeId, Marker> markers;
        // What the file's first list has.
        char bullet = '-';
    };

    // At a cursor on an empty line.
    [[nodiscard]] static std::optional<FormattedMarkdown> formattedLine(const markdown::TypingPlace& place,
                                                                        const std::vector<Selection>& selections,
                                                                        MarkdownFormat format, bool usesTabs,
                                                                        std::string_view lineBreak, bool isApartBelow);
    [[nodiscard]] std::optional<Edits> edits(MarkdownFormat format) const;
    [[nodiscard]] bool changesCode(MarkdownFormat format) const;
    // Whether every word is still there, and still what it was apart from what the command is for.
    [[nodiscard]] bool keepsText(const std::string& after, MarkdownFormat format) const;
    [[nodiscard]] static std::string signature(const markdown::Tree& tree, bool isWithHeadings);

    [[nodiscard]] static bool isLeaf(const Node& node);
    [[nodiscard]] std::vector<NodeId> leavesIn(const Selection& selection) const;
    [[nodiscard]] std::vector<NodeId> leaves() const;
    static void makeUnique(std::vector<NodeId>& ids);
    [[nodiscard]] std::pair<std::size_t, std::size_t> linesOf(const Selection& selection) const;
    [[nodiscard]] NodeId itemAround(NodeId id) const;
    [[nodiscard]] NodeId quoteAround(NodeId id) const;
    [[nodiscard]] int quotesAround(NodeId id) const;
    [[nodiscard]] std::vector<NodeId> containersOf(NodeId id) const;
    [[nodiscard]] std::optional<Extent> extentOf(const Selection& selection) const;
    [[nodiscard]] NodeId childAround(NodeId id, NodeId container) const;
    // Where a paragraph's or a heading's own text starts.
    [[nodiscard]] std::size_t contentStart(const Node& leaf) const;
    [[nodiscard]] std::size_t afterQuotes(const Line& line, int quotes) const;
    [[nodiscard]] Place inside(const Line& line, NodeId container, int more = 0) const;
    // What a line right after another starts with, to be in the same quotes and items.
    [[nodiscard]] std::string prefixOf(const Line& line, const Place& place) const;

    // Keeps a line apart from a paragraph that's to end right above it.
    void addGapBefore(const std::optional<Line>& line, Edits& edits) const;
    [[nodiscard]] bool joinsParagraph(const Line& line) const;

    [[nodiscard]] std::optional<Edits> headings(int level) const;
    void makeHeading(NodeId id, int level, Edits& edits) const;
    void removeHeadingMarks(const Node& heading, Edits& edits) const;
    void makePlain(const Node& heading, Edits& edits) const;
    [[nodiscard]] bool endsWithBreak(const Line& line) const;
    void joinLines(const Node& leaf, Edits& edits) const;
    [[nodiscard]] bool isUnderlined(const Node& heading) const;

    [[nodiscard]] std::vector<ListTarget> listTargets() const;
    [[nodiscard]] static bool isListed(const Node& item, MarkdownFormat format);
    [[nodiscard]] std::optional<Edits> lists(MarkdownFormat format) const;
    [[nodiscard]] Edits unlisted(const std::vector<ListTarget>& targets) const;
    [[nodiscard]] bool canBeTask(const Node& leaf) const;
    [[nodiscard]] bool relist(NodeId id, ListEdits& list) const;
    void enlist(NodeId id, ListEdits& list) const;
    [[nodiscard]] Marker nextMarker(NodeId id, bool isItem, const ListEdits& list) const;
    [[nodiscard]] bool isBulleted(NodeId id) const;
    void shift(NodeId id, const Line& first, int columns, Shifts& shifts) const;
    void addShifts(const Shifts& shifts, Edits& edits) const;
    [[nodiscard]] std::optional<Edits> checkedTasks() const;

    [[nodiscard]] std::optional<Edits> quotes() const;
    void addQuote(const Extent& extent, Edits& edits) const;
    void removeQuote(NodeId quote, const Extent& extent, Edits& edits) const;
    [[nodiscard]] std::optional<Edits> codeBlocks() const;
    void addFences(const Extent& extent, Edits& edits) const;
    void removeFences(const Node& code, Edits& edits) const;

    const std::vector<Selection>& selections_;
};

} // namespace transom
