#include "SyntaxTree.h"

#include "TransomCore/Characters.h"
#include "TransomCore/Language.h"

#include <algorithm>
#include <cstdlib>
#include <iterator>
#include <ranges>
#include <span>
#include <tuple>
#include <utility>

namespace transom {

namespace {

// Deep enough for a script in the HTML of a Markdown file, and what's in its template strings.
constexpr int kDeepest = 5;

struct TreeDeleter {
    void operator()(TSTree* tree) const { ts_tree_delete(tree); }
};
using TreePointer = std::unique_ptr<TSTree, TreeDeleter>;

struct ParserDeleter {
    void operator()(TSParser* parser) const { ts_parser_delete(parser); }
};

bool overlaps(ByteRange left, ByteRange right) {
    return left.start < right.end && right.start < left.end;
}

// Also when they only share an end, or one is empty.
bool touches(ByteRange left, ByteRange right) {
    return left.start <= right.end && right.start <= left.end;
}

bool touchesAny(std::span<const ByteRange> ranges, ByteRange range) {
    return std::ranges::any_of(ranges, [&](ByteRange other) { return touches(other, range); });
}

ByteRange shifted(ByteRange range, std::int64_t bytes) {
    return {.start = range.start + bytes, .end = range.end + bytes};
}

std::vector<ByteRange> intersected(std::span<const ByteRange> left, std::span<const ByteRange> right) {
    std::vector<ByteRange> result;
    auto other = right.begin();
    for (const ByteRange range : left) {
        while (other != right.end() && other->end <= range.start) {
            ++other;
        }
        for (auto next = other; next != right.end() && next->start < range.end; ++next) {
            result.push_back({.start = std::max(range.start, next->start), .end = std::min(range.end, next->end)});
        }
    }
    return result;
}

// In order, with those that touch joined.
void normalize(std::vector<ByteRange>& ranges) {
    std::ranges::sort(ranges, {}, [](ByteRange range) { return range.start; });
    std::vector<ByteRange> merged;
    for (const ByteRange range : ranges) {
        if (!merged.empty() && range.start <= merged.back().end) {
            merged.back().end = std::max(merged.back().end, range.end);
        } else {
            merged.push_back(range);
        }
    }
    ranges = std::move(merged);
}

ByteOffset moved(ByteOffset offset, const TextEdit& edit) {
    if (offset < edit.removed.start || (offset == edit.removed.start && !edit.removed.isEmpty())) {
        return offset;
    }
    if (offset >= edit.removed.end) {
        return offset + (edit.inserted - edit.removed.length());
    }
    return edit.removed.start;
}

// One that touches the edit grows to take in what was inserted.
ByteRange moved(ByteRange range, const TextEdit& edit) {
    const ByteOffset start = range.start <= edit.removed.start ? range.start : moved(range.start, edit);
    ByteOffset end = range.end;
    if (range.end >= edit.removed.end) {
        end = range.end + (edit.inserted - edit.removed.length());
    } else if (range.end > edit.removed.start) {
        end = edit.removed.start;
    }
    return {.start = start, .end = std::max(start, end)};
}

TSPoint point(const Rope& text, ByteOffset layerStart, std::int64_t offset) {
    const ByteOffset absolute = layerStart + offset;
    const LineIndex line = text.line(absolute);
    const LineIndex first = text.line(layerStart);
    const ByteOffset lineStart = std::max(text.lineStart(line), layerStart);
    return {.row = static_cast<std::uint32_t>(line.value - first.value),
            .column = static_cast<std::uint32_t>(absolute - lineStart)};
}

const char* readRope(void* payload, std::uint32_t offset, TSPoint /*position*/, std::uint32_t* count) {
    const Rope::Chunk chunk = static_cast<const Rope*>(payload)->chunk({offset});
    const auto skipped = chunk.text.empty() ? 0 : static_cast<std::size_t>(offset - chunk.start.value);
    *count = static_cast<std::uint32_t>(chunk.text.size() - skipped);
    return chunk.text.data() + skipped;
}

bool isPastDeadline(TSParseState* state) {
    return std::chrono::steady_clock::now() >
           *static_cast<const std::chrono::steady_clock::time_point*>(state->payload);
}

} // namespace

// A tree over part of its parent's text. Everything in it counts from its own start, so an edit before it
// moves it by changing one number.
struct SyntaxTree::Layer {
    const Grammar* grammar = nullptr;
    std::int32_t grammarIndex = 0;
    TreePointer tree;
    // From the parent's start.
    ByteRange extent;
    // The parts of the extent that are in this language, in order.
    std::vector<ByteRange> ranges;
    // What in the parent makes it this language, such as a tag and its attributes.
    ByteRange match;
    // The rest of the parent's text in the same language is in it too, as with the HTML around PHP.
    bool isCombined = false;
    bool keepsStyles = false;
    bool needsParse = true;
    // Where to look again for other languages.
    std::vector<ByteRange> touched;
    // In order.
    std::vector<std::unique_ptr<Layer>> children;

    [[nodiscard]] bool isWhole() const { return ranges.size() == 1 && ranges.front().length() == extent.length(); }

    [[nodiscard]] std::unique_ptr<Layer> copy() const {
        auto copied = std::make_unique<Layer>();
        copied->grammar = grammar;
        copied->grammarIndex = grammarIndex;
        copied->tree.reset(tree ? ts_tree_copy(tree.get()) : nullptr);
        copied->extent = extent;
        copied->ranges = ranges;
        copied->match = match;
        copied->isCombined = isCombined;
        copied->keepsStyles = keepsStyles;
        copied->needsParse = needsParse;
        copied->touched = touched;
        copied->children.reserve(children.size());
        for (const auto& child : children) {
            copied->children.push_back(child->copy());
        }
        return copied;
    }

    void edit(const Rope& before, const Rope& after, ByteOffset start, const TextEdit& edit) {
        if (tree) {
            const std::int64_t newEnd = edit.removed.start.value + edit.inserted;
            const TSInputEdit described{
                .start_byte = static_cast<std::uint32_t>(edit.removed.start.value),
                .old_end_byte = static_cast<std::uint32_t>(edit.removed.end.value),
                .new_end_byte = static_cast<std::uint32_t>(newEnd),
                .start_point = point(before, start, edit.removed.start.value),
                .old_end_point = point(before, start, edit.removed.end.value),
                .new_end_point = point(after, start, newEnd),
            };
            ts_tree_edit(tree.get(), &described);
        }
        needsParse = needsParse || touchesAny(ranges, edit.removed);
        extent.end = extent.end + (edit.inserted - edit.removed.length());
        for (std::vector<ByteRange>* moving : {&ranges, &touched}) {
            for (ByteRange& range : *moving) {
                range = moved(range, edit);
            }
        }
        std::erase_if(ranges, [&](ByteRange range) { return range.isEmpty() && extent.length() > 0; });
        touched.push_back({.start = edit.removed.start, .end = edit.removed.start + edit.inserted});
        editChildren(before, after, start, edit);
    }

    void editChildren(const Rope& before, const Rope& after, ByteOffset start, const TextEdit& edit) {
        bool isTaken = false;
        std::erase_if(children, [&](const std::unique_ptr<Layer>& child) {
            child->match = moved(child->match, edit);
            if (child->isCombined) {
                child->edit(before, after, start, edit);
                return false;
            }
            const ByteRange old = child->extent;
            const bool isInside = edit.removed.start >= old.start && edit.removed.end <= old.end;
            if (isInside && !isTaken) {
                isTaken = true;
                const TextEdit inner{.removed = shifted(edit.removed, -old.start.value), .inserted = edit.inserted};
                child->edit(before, after, start + old.start.value, inner);
                return false;
            }
            if (edit.removed.end <= old.start) {
                child->extent = shifted(old, edit.inserted - edit.removed.length());
                return false;
            }
            if (edit.removed.start >= old.end) {
                return false;
            }
            // The edit crosses one of its ends, so nothing in it can be kept.
            touched.push_back(moved(old, edit));
            return true;
        });
    }
};

struct SyntaxTree::Injection {
    std::int32_t grammar = 0;
    std::vector<ByteRange> ranges;
    ByteRange match;
    bool isCombined = false;
    bool keepsStyles = false;
};

// One call to `update`.
class SyntaxTree::Updater {
public:
    Updater(const Rope& text, const Deadline& deadline, std::vector<ByteRange>& changed)
        : text_(text), deadline_(deadline), changed_(changed) {}

    bool visit(Layer& layer, ByteOffset start, int depth) {
        if (layer.grammar == nullptr) {
            layer.grammar = Grammar::ready(layer.grammarIndex);
            if (layer.grammar == nullptr && (deadline_ || didParse_)) {
                return false;
            }
            if (layer.grammar == nullptr) {
                layer.grammar = &Grammar::get(layer.grammarIndex);
            }
        }
        if (layer.needsParse && !parse(layer, start)) {
            return false;
        }
        if (!layer.touched.empty() && !findChildren(layer, start, depth)) {
            return false;
        }
        return std::ranges::all_of(layer.children, [&](const std::unique_ptr<Layer>& child) {
            return visit(*child, start + child->extent.start.value, depth + 1);
        });
    }

private:
    bool parse(Layer& layer, ByteOffset start) {
        thread_local const std::unique_ptr<TSParser, ParserDeleter> kParser(ts_parser_new());
        TSParser* parser = kParser.get();
        ts_parser_set_language(parser, layer.grammar->parser);

        std::vector<TSRange> included;
        if (!layer.isWhole()) {
            for (const ByteRange range : layer.ranges) {
                included.push_back({.start_point = point(text_, start, range.start.value),
                                    .end_point = point(text_, start, range.end.value),
                                    .start_byte = static_cast<std::uint32_t>(range.start.value),
                                    .end_byte = static_cast<std::uint32_t>(range.end.value)});
            }
        }
        ts_parser_set_included_ranges(parser, included.data(), static_cast<std::uint32_t>(included.size()));

        Rope source = text_.slice({.start = start, .end = start + layer.extent.length()});
        const TSInput input{.payload = &source, .read = readRope, .encoding = TSInputEncodingUTF8, .decode = nullptr};
        std::chrono::steady_clock::time_point latest;
        TSParseOptions options{};
        if (deadline_) {
            latest = *deadline_;
            options = {.payload = &latest, .progress_callback = isPastDeadline};
        }
        TreePointer updated(ts_parser_parse_with_options(parser, layer.tree.get(), input, options));
        if (!updated) {
            ts_parser_reset(parser);
            return false;
        }
        if (layer.tree) {
            std::uint32_t count = 0;
            TSRange* ranges = ts_tree_get_changed_ranges(layer.tree.get(), updated.get(), &count);
            for (const TSRange& range : std::span(ranges, count)) {
                layer.touched.push_back({.start = {range.start_byte}, .end = {range.end_byte}});
            }
            std::free(ranges); // NOLINT(cppcoreguidelines-no-malloc): Tree-sitter allocated it.
        } else {
            layer.touched = {{.start = {0}, .end = {layer.extent.length()}}};
        }
        layer.tree = std::move(updated);
        layer.needsParse = false;
        didParse_ = true;
        return true;
    }

    bool findChildren(Layer& layer, ByteOffset start, int depth) {
        normalize(layer.touched);
        const ByteOffset end{layer.extent.length()};
        for (ByteRange& range : layer.touched) {
            range = {.start = std::min(range.start, end), .end = std::min(range.end, end)};
        }
        std::vector<Injection> found;
        if (depth < kDeepest && !injectionsIn(layer, start, found)) {
            return false;
        }
        replaceChildren(layer, start, found);
        for (const ByteRange range : layer.touched) {
            changed_.push_back(shifted(range, start.value));
        }
        layer.touched.clear();
        return true;
    }

    bool injectionsIn(const Layer& layer, ByteOffset start, std::vector<Injection>& found) const {
        const Grammar::Injections& injections = layer.grammar->injections;
        if (injections.query.isEmpty() || !injections.content) {
            return true;
        }
        const Rope source = text_.slice({.start = start, .end = start + layer.extent.length()});
        const TSNode root = ts_tree_root_node(layer.tree.get());
        for (const ByteRange range : layer.touched) {
            // One more byte on each side finds what the edit only touches.
            const ByteRange wider{.start = std::max(range.start - 1, ByteOffset{0}), .end = range.end + 1};
            const bool isDone =
                injections.query.eachMatch(root, source, wider, deadline_, [&](const TSQueryMatch& match) {
                    if (auto injection = injectionOf(match, layer, source)) {
                        found.push_back(std::move(*injection));
                    }
                });
            if (!isDone) {
                return false;
            }
        }
        // The same match can touch two edits.
        const auto order = [](const Injection& injection) {
            return std::tuple(injection.ranges.front().start.value, injection.grammar);
        };
        std::ranges::stable_sort(found, {}, order);
        const auto repeats = std::ranges::unique(found, {}, order);
        found.erase(repeats.begin(), repeats.end());
        return true;
    }

    static std::optional<Injection> injectionOf(const TSQueryMatch& match, const Layer& layer, const Rope& source) {
        const Grammar::Injections& injections = layer.grammar->injections;
        const auto setting = [&](std::string_view name) { return injections.query.setting(match.pattern_index, name); };
        Injection injection;
        injection.isCombined = setting("injection.combined") != nullptr;
        injection.keepsStyles = setting("injection.keeps-styles") != nullptr;
        const std::string* only = setting("injection.only");
        const bool isWhole = setting("injection.include-children") != nullptr;
        std::optional<std::int32_t> grammar;
        bool isFirst = true;
        for (const TSQueryCapture& capture : std::span(match.captures, match.capture_count)) {
            const ByteRange range = rangeOf(capture.node);
            injection.match = isFirst ? range
                                      : ByteRange{.start = std::min(injection.match.start, range.start),
                                                  .end = std::max(injection.match.end, range.end)};
            isFirst = false;
            if (capture.index == injections.content) {
                if (only != nullptr) {
                    addChildren(injection.ranges, capture.node, *only);
                } else if (isWhole) {
                    injection.ranges.push_back(range);
                } else {
                    addAroundChildren(injection.ranges, capture.node);
                }
            } else if (capture.index == injections.language) {
                constexpr std::int64_t kLongestName = 256;
                grammar = grammarNamed(
                    source.string({.start = range.start, .end = std::min(range.end, range.start + kLongestName)}));
            }
        }
        if (const std::string* language = setting("injection.language")) {
            grammar = grammarNamed(*language);
        }
        normalize(injection.ranges);
        if (setting("injection.after-first-line") != nullptr) {
            const ByteOffset next = source.lineStart(source.line(injection.match.start) + 1);
            std::erase_if(injection.ranges, [&](ByteRange range) { return range.end <= next; });
            if (!injection.ranges.empty()) {
                injection.ranges.front().start = std::max(injection.ranges.front().start, next);
            }
        }
        injection.ranges = intersected(injection.ranges, layer.ranges);
        if (!grammar || injection.ranges.empty()) {
            return std::nullopt;
        }
        injection.grammar = *grammar;
        return injection;
    }

    // The node without its named children, such as the `$name` in a string.
    static void addAroundChildren(std::vector<ByteRange>& ranges, TSNode node) {
        const ByteRange whole = rangeOf(node);
        ByteOffset next = whole.start;
        const std::uint32_t count = ts_node_named_child_count(node);
        for (std::uint32_t index = 0; index < count; ++index) {
            const ByteRange child = rangeOf(ts_node_named_child(node, index));
            if (next < child.start) {
                ranges.push_back({.start = next, .end = child.start});
            }
            next = std::max(next, child.end);
        }
        if (next < whole.end) {
            ranges.push_back({.start = next, .end = whole.end});
        }
    }

    // Only its children of one kind, as when a string's text is a child beside its quotes.
    static void addChildren(std::vector<ByteRange>& ranges, TSNode node, std::string_view kind) {
        const std::uint32_t count = ts_node_named_child_count(node);
        for (std::uint32_t index = 0; index < count; ++index) {
            const TSNode child = ts_node_named_child(node, index);
            if (ts_node_type(child) == kind) {
                ranges.push_back(rangeOf(child));
            }
        }
    }

    void replaceChildren(Layer& layer, ByteOffset start, std::vector<Injection>& found) {
        std::vector<std::unique_ptr<Layer>> kept;
        std::vector<std::unique_ptr<Layer>> old;
        for (std::unique_ptr<Layer>& child : layer.children) {
            const bool isTouched = child->isCombined || touchesAny(layer.touched, child->match);
            (isTouched ? old : kept).push_back(std::move(child));
        }
        for (Injection& injection : found) {
            if (!injection.isCombined) {
                kept.push_back(single(injection, old));
            }
        }
        for (std::unique_ptr<Layer>& child : old) {
            if (child && child->isCombined) {
                updateCombined(layer, start, *child, found);
                if (!child->ranges.empty()) {
                    kept.push_back(std::move(child));
                }
            }
        }
        addCombined(layer, found, kept);
        for (const std::unique_ptr<Layer>& child : old) {
            if (child) {
                changed_.push_back(shifted(child->extent, start.value));
            }
        }
        std::ranges::stable_sort(kept, {}, [](const std::unique_ptr<Layer>& child) {
            // Combined ones start where their parent does. They come first, and other languages go over them.
            return std::tuple(!child->isCombined, child->extent.start.value);
        });
        layer.children = std::move(kept);
    }

    static std::unique_ptr<Layer> single(Injection& injection, std::vector<std::unique_ptr<Layer>>& old) {
        const ByteRange extent{.start = injection.ranges.front().start, .end = injection.ranges.back().end};
        for (ByteRange& range : injection.ranges) {
            range = shifted(range, -extent.start.value);
        }
        const auto same = std::ranges::find_if(old, [&](const std::unique_ptr<Layer>& child) {
            return child && !child->isCombined && child->grammarIndex == injection.grammar && child->extent == extent;
        });
        std::unique_ptr<Layer> layer = same == old.end() ? std::make_unique<Layer>() : std::move(*same);
        layer->needsParse = layer->needsParse || layer->ranges != injection.ranges;
        layer->grammarIndex = injection.grammar;
        layer->extent = extent;
        layer->ranges = std::move(injection.ranges);
        layer->match = injection.match;
        layer->keepsStyles = injection.keepsStyles;
        return layer;
    }

    // Takes its part of what was found. The rest of its ranges, away from the edits, are still right.
    static void updateCombined(const Layer& parent, ByteOffset /*start*/, Layer& child, std::vector<Injection>& found) {
        std::vector<ByteRange> ranges;
        std::ranges::copy_if(child.ranges, std::back_inserter(ranges),
                             [&](ByteRange range) { return !touchesAny(parent.touched, range); });
        for (Injection& injection : found) {
            if (injection.isCombined && injection.grammar == child.grammarIndex) {
                std::ranges::copy(injection.ranges, std::back_inserter(ranges));
                injection.ranges.clear();
            }
        }
        normalize(ranges);
        child.needsParse = child.needsParse || ranges != child.ranges;
        child.ranges = std::move(ranges);
    }

    static void addCombined(const Layer& parent, std::vector<Injection>& found,
                            std::vector<std::unique_ptr<Layer>>& children) {
        for (Injection& first : found) {
            if (!first.isCombined || first.ranges.empty()) {
                continue;
            }
            auto layer = std::make_unique<Layer>();
            layer->grammarIndex = first.grammar;
            layer->extent = {.start = {0}, .end = {parent.extent.length()}};
            layer->isCombined = true;
            layer->keepsStyles = first.keepsStyles;
            updateCombined(parent, {}, *layer, found);
            children.push_back(std::move(layer));
        }
    }

    const Rope& text_;
    const Deadline& deadline_;
    std::vector<ByteRange>& changed_;
    bool didParse_ = false;
};

// Paints the styles of one range, a byte at a time, each layer over its parent.
class SyntaxTree::Painter {
public:
    Painter(const Rope& text, ByteRange range)
        : text_(text), range_(range),
          styles_(static_cast<std::size_t>(std::max<std::int64_t>(range.length(), 0)), StyleId::Plain) {}

    void visit(const Layer& layer, ByteOffset start, bool isRoot) {
        const ByteRange extent{.start = start, .end = start + layer.extent.length()};
        if (!layer.tree || !overlaps(extent, range_)) {
            return;
        }
        if (!isRoot && !layer.keepsStyles) {
            paint(layer, start, {.start = {0}, .end = {layer.extent.length()}}, StyleId::Plain);
        }
        paintCaptures(layer, start);
        for (const std::unique_ptr<Layer>& child : layer.children) {
            visit(*child, start + child->extent.start.value, false);
        }
    }

    std::vector<StyleId> take() { return std::move(styles_); }

private:
    struct Capture {
        ByteRange range;
        std::uint32_t pattern = 0;
        StyleId style = StyleId::Plain;
    };

    void paintCaptures(const Layer& layer, ByteOffset start) {
        const Rope source = text_.slice({.start = start, .end = start + layer.extent.length()});
        const ByteRange shown{.start = std::max(range_.start - start.value, ByteOffset{0}),
                              .end = std::min(range_.end - start.value, ByteOffset{layer.extent.length()})};
        std::vector<Capture> captures;
        const TSNode root = ts_tree_root_node(layer.tree.get());
        // Without a deadline, it always finishes.
        static_cast<void>(
            layer.grammar->highlights.eachMatch(root, source, shown, std::nullopt, [&](const TSQueryMatch& match) {
                for (const TSQueryCapture& capture : std::span(match.captures, match.capture_count)) {
                    if (const std::optional<StyleId> style = layer.grammar->styles[capture.index]) {
                        captures.push_back(
                            {.range = rangeOf(capture.node), .pattern = match.pattern_index, .style = *style});
                    }
                }
            }));
        // Inner nodes go over outer ones, and a later pattern over an earlier one.
        std::ranges::stable_sort(captures, {}, [](const Capture& capture) {
            return std::tuple(capture.range.start.value, -capture.range.end.value, capture.pattern);
        });
        for (const Capture& capture : captures) {
            paint(layer, start, capture.range, capture.style);
        }
    }

    void paint(const Layer& layer, ByteOffset start, ByteRange range, StyleId style) {
        auto part = std::ranges::upper_bound(layer.ranges, range.start, {}, &ByteRange::end);
        for (; part != layer.ranges.end() && part->start < range.end; ++part) {
            const ByteOffset from = std::max({start + std::max(part->start, range.start).value, range_.start});
            const ByteOffset until = std::min({start + std::min(part->end, range.end).value, range_.end});
            if (from < until) {
                std::fill(styles_.begin() + (from - range_.start), styles_.begin() + (until - range_.start), style);
            }
        }
    }

    const Rope& text_;
    ByteRange range_;
    std::vector<StyleId> styles_;
};

SyntaxTree::SyntaxTree(std::int32_t grammar) : root_(std::make_unique<Layer>()) {
    root_->grammarIndex = grammar;
}

SyntaxTree::~SyntaxTree() = default;
SyntaxTree::SyntaxTree(const SyntaxTree& other)
    : root_(other.root_->copy()), changed_(other.changed_), isCurrent_(other.isCurrent_) {}
SyntaxTree::SyntaxTree(SyntaxTree&&) noexcept = default;
SyntaxTree& SyntaxTree::operator=(SyntaxTree&&) noexcept = default;

void SyntaxTree::edit(const Rope& before, const Rope& after, const TextEdit& edit) {
    isCurrent_ = false;
    for (ByteRange& range : changed_) {
        range = moved(range, edit);
    }
    root_->edit(before, after, {0}, edit);
}

bool SyntaxTree::update(const Rope& text, const Deadline& deadline) {
    if (isCurrent_) {
        return true;
    }
    root_->extent = {.start = {0}, .end = text.endOffset()};
    root_->ranges = {root_->extent};
    isCurrent_ = Updater(text, deadline, changed_).visit(*root_, {0}, 0);
    return isCurrent_;
}

std::vector<ByteRange> SyntaxTree::takeChanged() {
    normalize(changed_);
    return std::exchange(changed_, {});
}

std::vector<StyleId> SyntaxTree::styles(const Rope& text, ByteRange range) const {
    Painter painter(text, range);
    painter.visit(*root_, {0}, true);
    return painter.take();
}

std::vector<Fold> SyntaxTree::folds(const Rope& text, ByteRange range) const {
    std::vector<Fold> found;
    const std::function<void(const Layer&, ByteOffset)> visit = [&](const Layer& layer, ByteOffset start) {
        const ByteRange extent{.start = start, .end = start + layer.extent.length()};
        if (!layer.tree || !overlaps(extent, range)) {
            return;
        }
        const Rope source = text.slice(extent);
        const std::vector<std::string> names = layer.grammar->folds().captureNames();
        const ByteRange shown{.start = std::max(range.start - start.value, ByteOffset{0}),
                              .end = range.end - start.value};
        const TSNode root = ts_tree_root_node(layer.tree.get());
        static_cast<void>(
            layer.grammar->folds().eachMatch(root, source, shown, std::nullopt, [&](const TSQueryMatch& match) {
                for (const TSQueryCapture& capture : std::span(match.captures, match.capture_count)) {
                    if (names[capture.index].starts_with('_')) {
                        continue;
                    }
                    ByteRange node = shifted(rangeOf(capture.node), start.value);
                    const bool isBody = names[capture.index] == "fold.body";
                    if (isBody) {
                        node.start = start + ts_node_start_byte(ts_node_parent(capture.node));
                    }
                    // Some nodes take in the newline after them.
                    while (node.start < node.end && text.lineStart(text.line(node.end)) == node.end) {
                        node.end = node.end - 1;
                    }
                    const LineIndex first = text.line(node.start);
                    const LineIndex last = text.line(node.end);
                    const bool isEndShown = !isBody && names[capture.index] != "fold.all";
                    const LineIndex hidden = isEndShown ? last - 1 : last;
                    if (node.start >= range.start && node.start < range.end && hidden > first) {
                        found.push_back({.start = first, .lastHidden = hidden, .isEndShown = isEndShown});
                    }
                }
            }));
        for (const std::unique_ptr<Layer>& child : layer.children) {
            visit(*child, start + child->extent.start.value);
        }
    };
    visit(*root_, {0});
    // The outermost of those that start on the same line.
    std::ranges::sort(found, {}, [](const Fold& fold) { return std::tuple(fold.start.value, -fold.lastHidden.value); });
    const auto repeats = std::ranges::unique(found, {}, &Fold::start);
    found.erase(repeats.begin(), repeats.end());
    return found;
}

std::vector<SyntaxTree::Reading> SyntaxTree::readings(ByteOffset offset) const {
    std::vector<Reading> found{{.layer = root_.get(), .start = {0}}};
    const auto reads = [&](const Layer& layer, ByteOffset start) {
        return std::ranges::any_of(layer.ranges, [&](ByteRange range) {
            return start + range.start.value <= offset && offset < start + range.end.value;
        });
    };
    for (bool isInnermost = false; !isInnermost;) {
        const Reading outer = found.back();
        isInnermost = true;
        // The last one is painted over the others, so it's the one that counts.
        for (const std::unique_ptr<Layer>& child : outer.layer->children | std::views::reverse) {
            const ByteOffset start = outer.start + child->extent.start.value;
            if (child->tree && reads(*child, start)) {
                found.push_back({.layer = child.get(), .start = start});
                isInnermost = false;
                break;
            }
        }
    }
    return found;
}

std::vector<std::int32_t> SyntaxTree::grammarsAt(ByteOffset offset) const {
    std::vector<std::int32_t> found;
    for (const Reading& reading : readings(offset)) {
        found.push_back(reading.layer->grammarIndex);
    }
    return found;
}

std::optional<ByteOffset> SyntaxTree::matchingBracket(const Rope& text, ByteOffset offset) const {
    const Reading reading = readings(offset).back();
    if (!reading.layer->tree) {
        return std::nullopt;
    }
    const auto byte = static_cast<std::uint32_t>(offset - reading.start);
    const TSNode root = ts_tree_root_node(reading.layer->tree.get());
    const TSNode leaf = ts_node_descendant_for_byte_range(root, byte, byte + 1);
    // Some grammars have brackets with a character before them as one token, such as `${` and `#[`.
    constexpr std::int64_t kLongestToken = 3;
    const auto textOf = [&](TSNode node) {
        const ByteRange range = shifted(rangeOf(node), reading.start.value);
        return range.length() <= kLongestToken ? text.string(range) : std::string();
    };
    const auto placeOf = [&](TSNode node, char bracket) -> std::optional<ByteOffset> {
        if (ts_node_is_named(node) || ts_node_is_missing(node)) {
            return std::nullopt;
        }
        const std::size_t found = textOf(node).find(bracket);
        return found == std::string::npos
                   ? std::nullopt
                   : std::optional(reading.start + ts_node_start_byte(node) + static_cast<std::int64_t>(found));
    };
    const char bracket = text.string({.start = offset, .end = offset + 1}).front();
    const std::optional<BracketKind> kind = bracketKind(bracket);
    if (!kind || !placeOf(leaf, bracket)) {
        return std::nullopt;
    }
    int depth = 0;
    const auto next = kind->isOpening ? ts_node_next_sibling : ts_node_prev_sibling;
    for (TSNode node = next(leaf); !ts_node_is_null(node); node = next(node)) {
        if (placeOf(node, bracket)) {
            ++depth;
        } else if (const std::optional<ByteOffset> place = placeOf(node, kind->partner)) {
            if (depth == 0) {
                return place;
            }
            --depth;
        }
    }
    return std::nullopt;
}

bool SyntaxTree::isBetweenJsxTags(ByteOffset offset) const {
    const Reading reading = readings(offset).back();
    if (!reading.layer->tree) {
        return false;
    }
    const auto byte = static_cast<std::uint32_t>(offset - reading.start);
    TSNode node = ts_node_descendant_for_byte_range(ts_tree_root_node(reading.layer->tree.get()), byte, byte + 1);
    while (!ts_node_is_null(node)) {
        const TSNode parent = ts_node_parent(node);
        if (ts_node_is_null(parent)) {
            return false;
        }
        const std::string_view kind = ts_node_type(parent);
        const bool isElement = kind == "jsx_element" || kind == "jsx_fragment";
        if (isElement && ts_node_start_byte(parent) < byte) {
            return ts_node_start_byte(node) == byte || std::string_view(ts_node_type(node)) == "jsx_text";
        }
        node = parent;
    }
    return false;
}

std::vector<std::string> SyntaxTree::grammarsWithErrors() const {
    std::vector<std::string> found;
    const std::function<void(const Layer&)> visit = [&](const Layer& layer) {
        if (layer.tree && ts_node_has_error(ts_tree_root_node(layer.tree.get()))) {
            found.emplace_back(layer.grammar->id);
        }
        for (const std::unique_ptr<Layer>& child : layer.children) {
            visit(*child);
        }
    };
    visit(*root_);
    return found;
}

} // namespace transom
