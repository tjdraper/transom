#include "MarkdownShapes.h"

#include "MarkdownEdits.h"
#include "MarkdownText.h"

#include <algorithm>
#include <utility>

namespace transom {

namespace {

class ShapeReader : public MarkdownText {
public:
    explicit ShapeReader(std::string_view text) : MarkdownText(text, false, "\n") {}

    [[nodiscard]] std::vector<MarkdownShape> shapes() const {
        std::vector<MarkdownShape> found;
        visitAll([&](NodeId id) {
            const Node& node = tree_[id];
            MarkdownShape shape{.isTable = node.kind == NodeKind::Table,
                                .start = startOf(node),
                                .end = endOf(node),
                                .textStart = startOf(node),
                                .textEnd = endOf(node),
                                .rows = {},
                                .isClosed = false};
            if (shape.isTable) {
                shape.rows = rowsOf(node);
                shape.textStart = startOf(tree_[tree_[node.firstChild].firstChild]);
                shape.textEnd = endOf(tree_[tree_[node.lastChild].lastChild]);
            } else if (node.kind == NodeKind::CodeBlock && node.isFenced) {
                shape.rows = {{node.literal, node.content.text()}};
                shape.isClosed = isClosed(node);
                if (const std::size_t size = node.content.size(); size > 0) {
                    shape.textStart = offsetOf(node.content.source(0, 1).start);
                    shape.textEnd = offsetOf(node.content.source(size - 1, size).start);
                }
            } else {
                return;
            }
            found.push_back(std::move(shape));
        });
        std::ranges::stable_sort(found, {}, &MarkdownShape::start);
        return found;
    }

private:
    [[nodiscard]] std::vector<std::vector<std::string>> rowsOf(const Node& table) const {
        std::vector<std::vector<std::string>> rows;
        for (NodeId row = table.firstChild; row != markdown::kNoNode; row = tree_[row].next) {
            std::vector<std::string>& cells = rows.emplace_back();
            for (NodeId cell = tree_[row].firstChild; cell != markdown::kNoNode; cell = tree_[cell].next) {
                cells.push_back(tree_[cell].content.text());
            }
        }
        return rows;
    }
};

} // namespace

std::vector<MarkdownShape> markdownShapes(std::string_view text) {
    return ShapeReader(text).shapes();
}

ByteRange withWholeShapes(std::string_view text, ByteRange range) {
    const auto start = static_cast<std::size_t>(range.start.value);
    const auto end = static_cast<std::size_t>(range.end.value);
    for (const MarkdownShape& shape : markdownShapes(text)) {
        if (start < end && start <= shape.textStart && end >= shape.textEnd) {
            range.start = std::min(range.start, ByteOffset{static_cast<std::int64_t>(shape.start)});
            range.end = std::max(range.end, ByteOffset{static_cast<std::int64_t>(shape.end)});
        }
    }
    return range;
}

bool endsShape(std::string_view text, ByteOffset place) {
    return std::ranges::any_of(markdownShapes(text),
                               [&](const MarkdownShape& shape) { return std::cmp_equal(shape.end, place.value); });
}

bool keepsCells(std::string_view text, const std::vector<Selection>& selections,
                const std::vector<TextChange>& changes) {
    const auto isAround = [&](const MarkdownShape& shape) {
        return shape.isTable && std::ranges::any_of(selections, [&](const Selection& selection) {
                   return std::cmp_less_equal(shape.start, selection.head.value) &&
                          std::cmp_less_equal(selection.head.value, shape.end);
               });
    };
    const std::vector<MarkdownShape> before = markdownShapes(text);
    if (std::ranges::none_of(before, isAround)) {
        return true;
    }
    const auto isAsLarge = [](const MarkdownShape& left, const MarkdownShape& right) {
        return left.isTable == right.isTable &&
               (!left.isTable ||
                (left.rows.size() == right.rows.size() && left.rows.front().size() == right.rows.front().size()));
    };
    return std::ranges::equal(before, markdownShapes(applied(text, changes)), isAsLarge);
}

bool keepsShapes(std::string_view text, const std::vector<TextChange>& changes) {
    std::vector<MarkdownShape> before = markdownShapes(text);
    std::erase_if(before, [&](const MarkdownShape& shape) {
        return std::ranges::any_of(changes, [&](const TextChange& change) {
            return std::cmp_less_equal(change.range.start.value, shape.start) &&
                   std::cmp_greater_equal(change.range.end.value, shape.end);
        });
    });
    return std::ranges::equal(
        before, markdownShapes(applied(text, changes)),
        [](const MarkdownShape& left, const MarkdownShape& right) { return left.saysTheSame(right); });
}

} // namespace transom
