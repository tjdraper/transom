#include "Tree.h"

#include "BlockReader.h"
#include "InlineReader.h"

#include <algorithm>
#include <iterator>
#include <map>
#include <set>

namespace transom::markdown {

NodeId Tree::add(NodeKind kind) {
    nodes_.emplace_back().kind = kind;
    return static_cast<NodeId>(nodes_.size()) - 1;
}

void Tree::append(NodeId parent, NodeId child) {
    remove(child);
    Node& node = (*this)[child];
    Node& above = (*this)[parent];
    node.parent = parent;
    node.previous = above.lastChild;
    if (above.lastChild == kNoNode) {
        above.firstChild = child;
    } else {
        (*this)[above.lastChild].next = child;
    }
    above.lastChild = child;
}

void Tree::insertAfter(NodeId before, NodeId added) {
    remove(added);
    Node& earlier = (*this)[before];
    Node& node = (*this)[added];
    node.parent = earlier.parent;
    node.previous = before;
    node.next = earlier.next;
    if (earlier.next == kNoNode) {
        (*this)[earlier.parent].lastChild = added;
    } else {
        (*this)[earlier.next].previous = added;
    }
    earlier.next = added;
}

void Tree::remove(NodeId id) {
    Node& node = (*this)[id];
    if (node.previous != kNoNode) {
        (*this)[node.previous].next = node.next;
    } else if (node.parent != kNoNode) {
        (*this)[node.parent].firstChild = node.next;
    }
    if (node.next != kNoNode) {
        (*this)[node.next].previous = node.previous;
    } else if (node.parent != kNoNode) {
        (*this)[node.parent].lastChild = node.previous;
    }
    node.parent = kNoNode;
    node.previous = kNoNode;
    node.next = kNoNode;
}

void Tree::putFootnotesBack() {
    const std::set<NodeId> used(usedFootnotes.begin(), usedFootnotes.end());
    std::map<NodeId, std::vector<NodeId>> written;
    for (const OutOfSight& each : outOfSight) {
        if (each.footnote != kNoNode && each.parent != kNoNode && used.contains(each.footnote)) {
            written[each.parent].push_back(each.footnote);
        }
    }
    const auto start = [&](NodeId id) { return (*this)[id].source.start; };
    for (auto& [parent, footnotes] : written) {
        std::vector<NodeId> children;
        for (NodeId child = (*this)[parent].firstChild; child != kNoNode; child = (*this)[child].next) {
            children.push_back(child);
        }
        std::ranges::sort(footnotes, {}, start);
        std::vector<NodeId> all;
        std::ranges::merge(children, footnotes, std::back_inserter(all), {}, start, start);
        for (const NodeId child : all) {
            append(parent, child);
        }
    }
}

Tree readMarkdown(std::string_view text, const Extensions& extensions) {
    Tree tree = BlockReader(text, extensions).read();
    const auto readInside = [&](NodeId from) {
        std::vector<NodeId> blocks;
        tree.walk(from, [&](NodeId id, bool isEntering) {
            const NodeKind kind = tree[id].kind;
            if (isEntering &&
                (kind == NodeKind::Paragraph || kind == NodeKind::Heading || kind == NodeKind::TableCell)) {
                blocks.push_back(id);
            }
        });
        for (const NodeId id : blocks) {
            InlineReader(tree, id, extensions).read();
        }
    };
    readInside(Tree::kRoot);
    // A footnote can refer to another, which then comes after it.
    // NOLINTNEXTLINE(modernize-loop-convert): reading one can add to them.
    for (std::size_t index = 0; index < tree.usedFootnotes.size(); ++index) {
        readInside(tree.usedFootnotes[index]);
    }
    return tree;
}

} // namespace transom::markdown
