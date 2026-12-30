#include "TransomCore/Rope.h"

#include "RopeNode.h"

#include <algorithm>
#include <vector>

namespace transom {

namespace {

using Node = Rope::Node;

// What's left of one text: the rest of a leaf, and then whole parts, of which the next is last.
class Walk {
public:
    Walk(const Node* root, bool isBackward) : isBackward_(isBackward) {
        if (root != nullptr) {
            rest_.push_back(root);
        }
    }

    [[nodiscard]] std::string_view text() const { return text_; }
    [[nodiscard]] const Node* next() const { return rest_.empty() ? nullptr : rest_.back(); }
    void skip() { rest_.pop_back(); }

    // Puts the halves of the next part in its place.
    void open() {
        const Node* node = rest_.back();
        rest_.pop_back();
        rest_.push_back(isBackward_ ? node->left.get() : node->right.get());
        rest_.push_back(isBackward_ ? node->right.get() : node->left.get());
    }

    bool fill() {
        while (text_.empty()) {
            const Node* node = next();
            if (node == nullptr || node->isMissing()) {
                return false;
            }
            if (!node->isLeaf()) {
                open();
                continue;
            }
            text_ = node->text();
            skip();
        }
        return true;
    }

    std::string_view take(std::size_t count) {
        const std::string_view taken = isBackward_ ? text_.substr(text_.size() - count) : text_.substr(0, count);
        text_ = isBackward_ ? text_.substr(0, text_.size() - count) : text_.substr(count);
        return taken;
    }

private:
    std::string_view text_;
    std::vector<const Node*> rest_;
    bool isBackward_;
};

std::int64_t sameIn(std::string_view one, std::string_view other, bool isBackward) {
    if (isBackward) {
        return std::distance(one.rbegin(),
                             std::ranges::mismatch(one.rbegin(), one.rend(), other.rbegin(), other.rend()).in1);
    }
    return std::distance(one.begin(), std::ranges::mismatch(one, other).in1);
}

std::int64_t same(const Node* one, const Node* other, bool isBackward) {
    Walk first(one, isBackward);
    Walk second(other, isBackward);
    std::int64_t count = 0;
    while (true) {
        if (first.text().empty() && second.text().empty()) {
            const Node* const left = first.next();
            const Node* const right = second.next();
            if (left == nullptr || right == nullptr) {
                return count;
            }
            if (left == right) {
                count += left->metrics.bytes;
                first.skip();
                second.skip();
                continue;
            }
            if (!left->isLeaf() && (left->metrics.bytes >= right->metrics.bytes || right->isLeaf())) {
                first.open();
                continue;
            }
            if (!right->isLeaf()) {
                second.open();
                continue;
            }
        }
        if (!first.fill() || !second.fill()) {
            return count;
        }
        const std::size_t size = std::min(first.text().size(), second.text().size());
        const std::string_view left = first.take(size);
        const std::string_view right = second.take(size);
        if (left.data() != right.data() && left != right) {
            return count + sameIn(left, right, isBackward);
        }
        count += static_cast<std::int64_t>(size);
    }
}

} // namespace

std::int64_t Rope::sameStart(const Rope& one, const Rope& other) {
    return same(one.root_.get(), other.root_.get(), false);
}

std::int64_t Rope::sameEnd(const Rope& one, const Rope& other) {
    return same(one.root_.get(), other.root_.get(), true);
}

} // namespace transom
