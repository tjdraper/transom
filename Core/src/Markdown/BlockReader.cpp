#include "BlockReader.h"

#include "HtmlTags.h"
#include "Letters.h"
#include "Links.h"
#include "TableRow.h"

#include <algorithm>
#include <array>
#include <charconv>
#include <utility>

namespace transom::markdown {

namespace {

constexpr int kCodeIndent = 4;
// Past this, what would start another quote or list is text.
constexpr int kDeepest = 100;
// The first of the kinds of HTML block that an empty line ends.
constexpr int kEndsAtBlank = 6;

bool acceptsLines(NodeKind kind) {
    return kind == NodeKind::Paragraph || kind == NodeKind::CodeBlock || kind == NodeKind::HtmlBlock;
}

bool canHold(NodeKind parent, NodeKind child) {
    switch (parent) {
    case NodeKind::Document:
    case NodeKind::BlockQuote:
    case NodeKind::Item:
    case NodeKind::Footnote:
        return child != NodeKind::Item;
    case NodeKind::List:
        return child == NodeKind::Item;
    default:
        return false;
    }
}

bool isRule(std::string_view line) {
    if (line.empty() || (line[0] != '*' && line[0] != '-' && line[0] != '_')) {
        return false;
    }
    int count = 0;
    for (const char character : line) {
        if (character == line[0]) {
            ++count;
        } else if (!isSpaceOrTab(character)) {
            return false;
        }
    }
    return count >= 3;
}

// How many of the same character a text starts with.
std::size_t repeated(std::string_view text) {
    return text.empty() ? 0 : std::min(text.find_first_not_of(text[0]), text.size());
}

// Without its last newline, and the blank lines in front of that.
void cutBlankEnd(MappedText& content) {
    while (true) {
        const std::string& text = content.text();
        const std::size_t newline = text.rfind('\n');
        if (newline == std::string::npos || !isBlank(std::string_view(text).substr(newline))) {
            return;
        }
        content.cut(newline);
    }
}

} // namespace

// MARK: Lines

Tree BlockReader::read() {
    std::size_t start = 0;
    // A byte order mark isn't part of the text.
    if (text_.starts_with("\xEF\xBB\xBF")) {
        start = 3;
    }
    while (start < text_.size()) {
        const std::size_t end = std::min(text_.find_first_of("\r\n", start), text_.size());
        lines_.push_back({.start = static_cast<std::int64_t>(start), .end = static_cast<std::int64_t>(end)});
        const bool isPair = end + 1 < text_.size() && text_[end] == '\r' && text_[end + 1] == '\n';
        start = end + (isPair ? 2 : 1);
    }
    if (extensions_.frontMatter) {
        skipFrontMatter();
    }
    for (; lineNumber_ < std::ssize(lines_); ++lineNumber_) {
        const Line& line = lines_[static_cast<std::size_t>(lineNumber_)];
        lineStart_ = line.start;
        line_ = text_.substr(static_cast<std::size_t>(line.start), static_cast<std::size_t>(line.end - line.start));
        readLine();
    }
    while (tip_ != kNoNode) {
        finish(tip_, std::max<std::int64_t>(lineNumber_ - 1, 0));
    }
    finishAll();
    return std::move(tree_);
}

ByteOffset BlockReader::lineEnd(std::int64_t line) const {
    if (lines_.empty()) {
        return {0};
    }
    return {lines_[static_cast<std::size_t>(std::clamp<std::int64_t>(line, 0, std::ssize(lines_) - 1))].end};
}

// Settings between two lines of `---`, at the very start.
void BlockReader::skipFrontMatter() {
    const auto line = [&](std::size_t index) {
        const Line& found = lines_[index];
        return trimmed(
            text_.substr(static_cast<std::size_t>(found.start), static_cast<std::size_t>(found.end - found.start)));
    };
    if (lines_.size() < 3 || line(0) != "---") {
        return;
    }
    const auto isSetting = [&](std::size_t index) {
        return line(index).find(':') != std::string_view::npos || line(index).starts_with('#');
    };
    // Text after a rule isn't settings. The first line of them can have nothing in it yet while it's being typed.
    const bool isBeingTyped =
        extensions_.isEditing && lines_.size() > 3 && isSetting(2) && line(1).find(' ') == std::string_view::npos;
    if (line(1) != "---" && !isSetting(1) && !isBeingTyped) {
        return;
    }
    for (std::size_t index = 1; index < lines_.size(); ++index) {
        if (line(index) != "---") {
            continue;
        }
        const NodeId id = tree_.add(NodeKind::FrontMatter);
        tree_.append(Tree::kRoot, id);
        Node& node = tree_[id];
        node.isOpen = false;
        node.lastLine = static_cast<std::int64_t>(index);
        node.source = {.start = {lines_[0].start}, .end = {lines_[index].end}};
        for (std::size_t inside = 1; inside < index; ++inside) {
            const Line& found = lines_[inside];
            node.content.append(
                text_.substr(static_cast<std::size_t>(found.start), static_cast<std::size_t>(found.end - found.start)),
                found.start);
            addLineEnd(node.content, found.end);
        }
        lineNumber_ = static_cast<std::int64_t>(index) + 1;
        return;
    }
}

void BlockReader::findNextNonspace() {
    std::size_t offset = offset_;
    int column = column_;
    while (offset < line_.size() && isSpaceOrTab(line_[offset])) {
        column += line_[offset] == '\t' ? kCodeIndent - (column % kCodeIndent) : 1;
        ++offset;
    }
    isBlank_ = offset == line_.size();
    nonspace_ = offset;
    nonspaceColumn_ = column;
    indent_ = column - column_;
}

void BlockReader::advance(int count, bool countsColumns) {
    while (count > 0 && offset_ < line_.size()) {
        if (line_[offset_] != '\t') {
            isTabPartlyUsed_ = false;
            ++offset_;
            ++column_;
            --count;
            continue;
        }
        const int toTab = kCodeIndent - (column_ % kCodeIndent);
        if (countsColumns) {
            isTabPartlyUsed_ = toTab > count;
            const int taken = std::min(count, toTab);
            column_ += taken;
            offset_ += isTabPartlyUsed_ ? 0 : 1;
            count -= taken;
        } else {
            isTabPartlyUsed_ = false;
            column_ += toTab;
            ++offset_;
            --count;
        }
    }
}

void BlockReader::advanceToNonspace() {
    offset_ = nonspace_;
    column_ = nonspaceColumn_;
    isTabPartlyUsed_ = false;
}

void BlockReader::readLine() {
    NodeId container = Tree::kRoot;
    oldTip_ = tip_;
    offset_ = 0;
    column_ = 0;
    isBlank_ = false;
    isTabPartlyUsed_ = false;
    depth_ = 0;

    for (NodeId last = tree_[container].lastChild; last != kNoNode && tree_[last].isOpen;
         last = tree_[container].lastChild) {
        findNextNonspace();
        const Continuing result = continues(last);
        if (result == Continuing::LineDone) {
            return;
        }
        if (result == Continuing::No) {
            break;
        }
        container = last;
        ++depth_;
    }
    isAllClosed_ = container == oldTip_;
    lastMatched_ = container;

    bool isLeaf = tree_[container].kind != NodeKind::Paragraph && acceptsLines(tree_[container].kind);
    while (!isLeaf) {
        findNextNonspace();
        const Starting result = start(container);
        if (result == Starting::LineDone) {
            return;
        }
        if (result == Starting::None) {
            advanceToNonspace();
            break;
        }
        container = tip_;
        ++depth_;
        isLeaf = result == Starting::Leaf;
    }

    if (isLazy()) {
        addLine();
        return;
    }
    closeUnmatched();
    const NodeKind kind = tree_[container].kind;
    if (acceptsLines(kind)) {
        addLine();
        if (kind == NodeKind::HtmlBlock && endsHtmlBlock(line_.substr(offset_), tree_[container].htmlKind)) {
            finish(container, lineNumber_);
        }
    } else if (kind == NodeKind::Table && !isBlank_) {
        MappedText row;
        row.append(line_.substr(offset_), lineStart_ + static_cast<std::int64_t>(offset_));
        addRow(container, row, false);
    } else if (offset_ < line_.size() && !isBlank_) {
        addChild(NodeKind::Paragraph, offset_);
        advanceToNonspace();
        addLine();
    }
}

// Whether the line goes on with a paragraph that its marks say nothing about.
bool BlockReader::isLazy() const {
    return !isAllClosed_ && !isBlank_ && tree_[tip_].kind == NodeKind::Paragraph;
}

// MARK: Going on with a block

BlockReader::Continuing BlockReader::continues(NodeId id) {
    const Node& block = tree_[id];
    switch (block.kind) {
    case NodeKind::BlockQuote:
        if (indent_ >= kCodeIndent || at(nonspace_) != '>') {
            return Continuing::No;
        }
        advanceToNonspace();
        advance(1);
        if (isSpaceOrTab(at(offset_))) {
            advance(1, true);
        }
        return Continuing::Yes;
    case NodeKind::Item:
        return continuesItem(block.marker.markerOffset + block.marker.padding, block.firstChild == kNoNode);
    case NodeKind::Footnote:
        return continuesItem(kCodeIndent, block.firstChild == kNoNode);
    case NodeKind::CodeBlock:
        return continuesCode(block, id);
    case NodeKind::HtmlBlock:
        return isBlank_ && block.htmlKind >= kEndsAtBlank ? Continuing::No : Continuing::Yes;
    case NodeKind::Paragraph:
    case NodeKind::Table:
        return isBlank_ ? Continuing::No : Continuing::Yes;
    case NodeKind::List:
        return Continuing::Yes;
    default:
        return Continuing::No;
    }
}

BlockReader::Continuing BlockReader::continuesItem(int needed, bool isEmpty) {
    if (isBlank_) {
        if (isEmpty) {
            return Continuing::No;
        }
        advanceToNonspace();
        return Continuing::Yes;
    }
    if (indent_ < needed) {
        return Continuing::No;
    }
    advance(needed, true);
    return Continuing::Yes;
}

BlockReader::Continuing BlockReader::continuesCode(const Node& block, NodeId id) {
    if (!block.isFenced) {
        if (indent_ >= kCodeIndent) {
            advance(kCodeIndent, true);
        } else if (isBlank_) {
            advanceToNonspace();
        } else {
            return Continuing::No;
        }
        return Continuing::Yes;
    }
    if (indent_ < kCodeIndent && at(nonspace_) == block.fence) {
        const std::size_t length = repeated(rest());
        if (std::cmp_greater_equal(length, block.fenceLength) && isBlank(rest().substr(length))) {
            // Whatever is open in it can only be the block itself.
            finish(id, lineNumber_);
            return Continuing::LineDone;
        }
    }
    for (int count = block.fenceOffset; count > 0 && isSpaceOrTab(at(offset_)); --count) {
        advance(1, true);
    }
    return Continuing::Yes;
}

// MARK: Starting a block

BlockReader::Starting BlockReader::start(NodeId container) {
    const bool isIndented = indent_ >= kCodeIndent;
    if (isIndented) {
        const NodeKind tip = tree_[tip_].kind;
        if (tip == NodeKind::Paragraph || isBlank_) {
            return Starting::None;
        }
        advance(kCodeIndent, true);
        closeUnmatched();
        addChild(NodeKind::CodeBlock, offset_);
        return Starting::Leaf;
    }
    if (isBlank_) {
        return Starting::None;
    }
    if (at(nonspace_) == '>' && depth_ < kDeepest) {
        const std::size_t start = nonspace_;
        advanceToNonspace();
        advance(1);
        if (isSpaceOrTab(at(offset_))) {
            advance(1, true);
        }
        closeUnmatched();
        addChild(NodeKind::BlockQuote, start);
        return Starting::Container;
    }
    // In this order, since a line can look like more than one.
    using Start = Starting (BlockReader::*)(NodeId);
    constexpr std::array<Start, 8> kStarts = {
        &BlockReader::startHeading, &BlockReader::startFence,    &BlockReader::startHtml, &BlockReader::startUnderlined,
        &BlockReader::startRule,    &BlockReader::startFootnote, &BlockReader::startItem, &BlockReader::startTable};
    for (const Start start : kStarts) {
        if (const Starting result = (this->*start)(container); result != Starting::None) {
            return result;
        }
    }
    return Starting::None;
}

BlockReader::Starting BlockReader::startRule(NodeId /*container*/) {
    if (!isRule(rest())) {
        return Starting::None;
    }
    closeUnmatched();
    addChild(NodeKind::Rule, nonspace_);
    advanceToEnd();
    return Starting::Leaf;
}

BlockReader::Starting BlockReader::startHeading(NodeId /*container*/) {
    const std::string_view line = rest();
    const std::size_t level = line[0] == '#' ? repeated(line) : 0;
    if (level == 0 || level > 6 || (level < line.size() && !isSpaceOrTab(line[level]))) {
        return Starting::None;
    }
    closeUnmatched();
    const NodeId id = addChild(NodeKind::Heading, nonspace_);
    std::string_view text = trimmed(line.substr(level));
    // The marks at the end only count after a space.
    const std::size_t end = text.find_last_not_of('#');
    if (end == std::string_view::npos) {
        text = {};
    } else if (end + 1 < text.size() && isSpaceOrTab(text[end])) {
        text = trimmed(text.substr(0, end));
    }
    Node& node = tree_[id];
    node.level = static_cast<int>(level);
    node.content.append(text, text.empty() ? 0 : lineStart_ + (text.data() - line_.data()));
    advanceToEnd();
    return Starting::Leaf;
}

BlockReader::Starting BlockReader::startFence(NodeId /*container*/) {
    const std::string_view line = rest();
    if (line[0] != '`' && line[0] != '~') {
        return Starting::None;
    }
    const std::size_t length = repeated(line);
    const std::string_view info = line.substr(length);
    if (length < 3 || (line[0] == '`' && info.find('`') != std::string_view::npos)) {
        return Starting::None;
    }
    closeUnmatched();
    const NodeId id = addChild(NodeKind::CodeBlock, nonspace_);
    Node& node = tree_[id];
    node.isFenced = true;
    node.fence = line[0];
    node.fenceLength = static_cast<int>(length);
    node.fenceOffset = indent_;
    node.literal = unescaped(trimmed(info));
    return Starting::LineDone;
}

// Whether what ends a block of one of the first five kinds is somewhere below. Each answer is kept, so that the text is
// only gone through once.
bool BlockReader::hasHtmlEnd(int kind) {
    std::size_t& known = htmlEnds_.at(static_cast<std::size_t>(kind));
    if (known == std::string_view::npos || std::cmp_greater(known, lineNumber_)) {
        return known != std::string_view::npos;
    }
    for (auto line = static_cast<std::size_t>(lineNumber_); line < lines_.size(); ++line) {
        const Line& found = lines_[line];
        const std::size_t start =
            static_cast<std::size_t>(found.start) + (std::cmp_equal(line, lineNumber_) ? nonspace_ : 0);
        if (endsHtmlBlock(text_.substr(start, static_cast<std::size_t>(found.end) - start), kind)) {
            known = line + 1;
            return true;
        }
    }
    known = std::string_view::npos;
    return false;
}

BlockReader::Starting BlockReader::startHtml(NodeId container) {
    const bool isInParagraph = tree_[container].kind == NodeKind::Paragraph || isLazy();
    const int kind = htmlBlockKind(rest(), isInParagraph);
    if (kind == 0) {
        return Starting::None;
    }
    closeUnmatched();
    tree_[addChild(NodeKind::HtmlBlock, offset_)].htmlKind =
        extensions_.isEditing && kind < kEndsAtBlank && !hasHtmlEnd(kind) ? kEndsAtBlank : kind;
    return Starting::Leaf;
}

// A heading whose text is the paragraph above.
BlockReader::Starting BlockReader::startUnderlined(NodeId container) {
    const std::string_view line = rest();
    if (tree_[container].kind != NodeKind::Paragraph || (line[0] != '=' && line[0] != '-') ||
        !isBlank(line.substr(repeated(line)))) {
        return Starting::None;
    }
    closeUnmatched();
    finishParagraph(container);
    Node& node = tree_[container];
    if (node.content.isEmpty()) {
        return Starting::None;
    }
    node.kind = NodeKind::Heading;
    node.level = line[0] == '=' ? 1 : 2;
    advanceToEnd();
    return Starting::Leaf;
}

BlockReader::Starting BlockReader::startFootnote(NodeId /*container*/) {
    const std::string_view line = rest();
    if (!extensions_.footnotes || depth_ >= kDeepest || !line.starts_with("[^")) {
        return Starting::None;
    }
    const std::size_t end = line.find_first_of("] \t");
    if (end == std::string_view::npos || end == 2 || line[end] != ']' || end + 1 >= line.size() ||
        line[end + 1] != ':') {
        return Starting::None;
    }
    closeUnmatched();
    const NodeId id = addChild(NodeKind::Footnote, nonspace_);
    tree_[id].label = normalizedLabel(line.substr(2, end - 2));
    advanceToNonspace();
    advance(static_cast<int>(end) + 2);
    findNextNonspace();
    advanceToNonspace();
    return Starting::Container;
}

bool BlockReader::readMarker(NodeId container, ListMarker& marker) {
    const std::string_view line = rest();
    const bool isInParagraph = tree_[container].kind == NodeKind::Paragraph;
    marker.markerOffset = indent_;
    std::size_t length = 1;
    if (line[0] == '*' || line[0] == '+' || line[0] == '-') {
        marker.character = line[0];
    } else {
        constexpr std::size_t kMostDigits = 9;
        const std::size_t digits = std::min(line.find_first_not_of("0123456789"), line.size());
        if (digits == 0 || digits > kMostDigits || digits == line.size() ||
            (line[digits] != '.' && line[digits] != ')')) {
            return false;
        }
        const char* const start = line.data();
        std::from_chars(start, std::next(start, static_cast<std::ptrdiff_t>(digits)), marker.start);
        marker.isOrdered = true;
        marker.character = line[digits];
        length = digits + 1;
        if (isInParagraph && marker.start != 1) {
            return false;
        }
    }
    if (length < line.size() && !isSpaceOrTab(line[length])) {
        return false;
    }
    if (isInParagraph && isBlank(line.substr(length))) {
        return false;
    }
    advanceToNonspace();
    advance(static_cast<int>(length), true);
    const int column = column_;
    const std::size_t offset = offset_;
    do {
        advance(1, true);
    } while (column_ - column <= kCodeIndent && isSpaceOrTab(at(offset_)));
    const int spaces = column_ - column;
    if (spaces > kCodeIndent || spaces < 1 || offset_ >= line_.size()) {
        marker.padding = static_cast<int>(length) + 1;
        column_ = column;
        offset_ = offset;
        isTabPartlyUsed_ = false;
        if (isSpaceOrTab(at(offset_))) {
            advance(1, true);
        }
    } else {
        marker.padding = static_cast<int>(length) + spaces;
    }
    return true;
}

BlockReader::Starting BlockReader::startItem(NodeId container) {
    ListMarker marker;
    const std::size_t start = nonspace_;
    if (depth_ >= kDeepest || !readMarker(container, marker)) {
        return Starting::None;
    }
    closeUnmatched();
    const auto goesOn = [&](const Node& list) {
        return list.kind == NodeKind::List && list.marker.isOrdered == marker.isOrdered &&
               list.marker.character == marker.character;
    };
    if (!goesOn(tree_[tip_])) {
        tree_[addChild(NodeKind::List, start)].marker = marker;
    }
    tree_[addChild(NodeKind::Item, start)].marker = marker;
    return Starting::Container;
}

BlockReader::Starting BlockReader::startTable(NodeId container) {
    if (!extensions_.tables || tree_[container].kind != NodeKind::Paragraph || tree_[container].content.isEmpty()) {
        return Starting::None;
    }
    const std::vector<CellAlignment> columns = tableColumns(rest());
    if (columns.empty()) {
        return Starting::None;
    }
    // The last line so far has the names of the columns.
    const std::string& text = tree_[container].content.text();
    const std::size_t end = text.size() - 1;
    const std::size_t before = end == 0 ? std::string::npos : text.rfind('\n', end - 1);
    const std::size_t start = before == std::string::npos ? 0 : before + 1;
    const MappedText header = tree_[container].content.slice(start, end);
    if (tableCells(header).size() != columns.size()) {
        return Starting::None;
    }
    closeUnmatched();
    NodeId table = container;
    if (start == 0) {
        tree_[table].kind = NodeKind::Table;
        tree_[table].content = {};
    } else {
        tree_[container].content.cut(start);
        finish(container, lineNumber_ - 2);
        table = addChild(NodeKind::Table, nonspace_);
        tree_[table].firstLine = lineNumber_ - 1;
        tree_[table].source.start = header.source(0, header.size()).start;
    }
    tree_[table].columns = columns;
    addRow(table, header, true);
    advanceToEnd();
    return Starting::LineDone;
}

NodeId BlockReader::addRow(NodeId table, const MappedText& line, bool isHeader) {
    const NodeId row = tree_.add(NodeKind::TableRow);
    tree_.append(table, row);
    tree_[row].isOpen = false;
    tree_[row].isHeader = isHeader;
    tree_[row].source = line.source(0, line.size());
    std::vector<CellText> cells = tableCells(line);
    const std::vector<CellAlignment> columns = tree_[table].columns;
    for (std::size_t index = 0; index < columns.size(); ++index) {
        const NodeId id = tree_.add(NodeKind::TableCell);
        tree_.append(row, id);
        Node& cell = tree_[id];
        cell.isOpen = false;
        cell.isHeader = isHeader;
        cell.alignment = columns[index];
        const ByteOffset end = tree_[row].source.end;
        cell.source = {.start = end, .end = end};
        if (index < cells.size()) {
            cell.content = std::move(cells[index].text);
            cell.source = cell.content.isEmpty() ? ByteRange{.start = cells[index].place, .end = cells[index].place}
                                                 : cell.content.source(0, cell.content.size());
        }
    }
    return row;
}

// MARK: Adding and finishing blocks

NodeId BlockReader::addChild(NodeKind kind, std::size_t offset) {
    while (!canHold(tree_[tip_].kind, kind)) {
        finish(tip_, lineNumber_ - 1);
    }
    const NodeId id = tree_.add(kind);
    tree_.append(tip_, id);
    Node& node = tree_[id];
    node.firstLine = lineNumber_;
    node.lastLine = lineNumber_;
    node.source.start = {lineStart_ + static_cast<std::int64_t>(offset)};
    node.source.end = node.source.start;
    tip_ = id;
    return id;
}

void BlockReader::addLine() {
    MappedText& content = tree_[tip_].content;
    const std::int64_t source = lineStart_ + static_cast<std::int64_t>(offset_);
    if (isTabPartlyUsed_) {
        constexpr std::string_view kSpaces = "    ";
        content.appendInstead(kSpaces.substr(static_cast<std::size_t>(column_ % kCodeIndent)),
                              {.start = {source}, .end = {source + 1}});
        ++offset_;
    }
    content.append(line_.substr(std::min(offset_, line_.size())), lineStart_ + static_cast<std::int64_t>(offset_));
    addLineEnd(content, lineStart_ + static_cast<std::int64_t>(line_.size()));
}

void BlockReader::addLineEnd(MappedText& content, std::int64_t end) const {
    const std::string_view rest = text_.substr(static_cast<std::size_t>(end));
    const std::string_view ending = rest.substr(0, rest.starts_with("\r\n") ? 2 : 1);
    if (ending == "\n") {
        content.append(ending, end);
    } else {
        content.appendInstead("\n", {.start = {end}, .end = {end + static_cast<std::int64_t>(ending.size())}});
    }
}

void BlockReader::closeUnmatched() {
    if (isAllClosed_) {
        return;
    }
    while (oldTip_ != lastMatched_) {
        const NodeId parent = tree_[oldTip_].parent;
        finish(oldTip_, lineNumber_ - 1);
        oldTip_ = parent;
    }
    isAllClosed_ = true;
}

void BlockReader::finish(NodeId id, std::int64_t line) {
    const NodeId parent = tree_[id].parent;
    Node& node = tree_[id];
    node.isOpen = false;
    node.lastLine = std::max(line, node.firstLine);
    switch (node.kind) {
    case NodeKind::CodeBlock:
        finishCode(node);
        break;
    case NodeKind::HtmlBlock:
        cutBlankEnd(node.content);
        break;
    case NodeKind::List:
        finishList(id);
        break;
    case NodeKind::Item:
    case NodeKind::Footnote:
        node.lastLine = node.lastChild == kNoNode ? node.firstLine : tree_[node.lastChild].lastLine;
        break;
    default:
        break;
    }
    node.source.end = std::max(lineEnd(node.lastLine), node.source.start);
    if (node.kind == NodeKind::Paragraph) {
        finishParagraph(id);
        if (tree_[id].content.isEmpty()) {
            tree_.remove(id);
        }
    }
    tip_ = parent;
}

// Takes out the definitions that links refer to.
void BlockReader::finishParagraph(NodeId id) {
    Node& node = tree_[id];
    std::size_t start = 0;
    int count = 0;
    const std::string_view text = node.content.text();
    while (start < text.size() && text[start] == '[') {
        const auto definition = definitionAt(text.substr(start));
        if (!definition) {
            break;
        }
        tree_.references.try_emplace(definition->label,
                                     Reference{.address = definition->end.address, .title = definition->end.title});
        start += definition->end.length;
        ++count;
    }
    if (start == 0) {
        return;
    }
    const std::size_t end = text.substr(0, start).find_last_not_of(" \t\n") + 1;
    tree_.outOfSight.push_back({.parent = node.parent, .source = node.content.source(0, end), .count = count});
    if (isBlank(text.substr(start))) {
        node.content = {};
        // The line being read can still turn out to be its text.
        node.source.start = {lineStart_ + static_cast<std::int64_t>(nonspace_)};
    } else {
        node.content = node.content.slice(start, text.size());
        node.source.start = node.content.source(0, 1).start;
    }
}

void BlockReader::finishCode(Node& block) const {
    if (block.isFenced) {
        return;
    }
    const std::string_view text = block.content.text();
    std::size_t end = text.size();
    while (end > 0) {
        const std::size_t before = end < 2 ? std::string_view::npos : text.rfind('\n', end - 2);
        const std::size_t start = before == std::string_view::npos ? 0 : before + 1;
        if (!isBlank(text.substr(start, end - start))) {
            break;
        }
        end = start;
    }
    block.content.cut(end);
    const auto lines = std::ranges::count(block.content.text(), '\n');
    block.lastLine = block.firstLine + std::max<std::int64_t>(lines - 1, 0);
}

bool BlockReader::isFollowedByBlank(NodeId block) const {
    const NodeId next = tree_[block].next;
    return next != kNoNode && tree_[next].firstLine > tree_[block].lastLine + 1;
}

void BlockReader::finishList(NodeId id) {
    for (NodeId item = tree_[id].firstChild; item != kNoNode; item = tree_[item].next) {
        bool isLoose = isFollowedByBlank(item);
        for (NodeId child = tree_[item].firstChild; child != kNoNode && !isLoose; child = tree_[child].next) {
            isLoose = isFollowedByBlank(child);
        }
        if (isLoose) {
            tree_[id].isTight = false;
            break;
        }
    }
    tree_[id].lastLine = tree_[tree_[id].lastChild].lastLine;
}

// What can only be told once every block is there.
void BlockReader::finishAll() {
    std::vector<NodeId> footnotes;
    tree_.walk(Tree::kRoot, [&](NodeId id, bool isEntering) {
        if (!isEntering) {
            return;
        }
        const Node& node = tree_[id];
        if (node.kind == NodeKind::Item && extensions_.taskLists) {
            readTask(id);
        } else if (node.kind == NodeKind::BlockQuote && extensions_.alerts && node.parent == Tree::kRoot) {
            readAlert(id);
        } else if (node.kind == NodeKind::Footnote) {
            footnotes.push_back(id);
        }
    });
    // They show at the end, in the order of what refers to them.
    for (const NodeId id : footnotes) {
        tree_.outOfSight.push_back({.parent = tree_[id].parent, .source = tree_[id].source, .footnote = id});
        tree_.remove(id);
        tree_.footnotes.try_emplace(tree_[id].label, id);
    }
    tree_[Tree::kRoot].source = {.start = {0}, .end = {static_cast<std::int64_t>(text_.size())}};
}

void BlockReader::readTask(NodeId item) {
    const NodeId first = tree_[item].firstChild;
    if (first == kNoNode || tree_[first].kind != NodeKind::Paragraph) {
        return;
    }
    MappedText& content = tree_[first].content;
    const std::string_view text = content.text();
    if (text.size() < 4 || text[0] != '[' || text[2] != ']' || !isSpace(text[3]) ||
        (text[1] != ' ' && lowered(text[1]) != 'x')) {
        return;
    }
    tree_[item].task = text[1] == ' ' ? TaskState::Open : TaskState::Done;
    tree_[item].taskSource = content.source(0, 3);
    std::size_t start = 3;
    while (start < text.size() && isSpace(text[start])) {
        ++start;
    }
    content = content.slice(start, text.size());
}

void BlockReader::readAlert(NodeId quote) {
    constexpr std::array<std::string_view, 5> kKinds = {"note", "tip", "important", "warning", "caution"};
    const NodeId first = tree_[quote].firstChild;
    if (first == kNoNode || tree_[first].kind != NodeKind::Paragraph) {
        return;
    }
    MappedText& content = tree_[first].content;
    const std::string& text = content.text();
    const std::size_t end = text.find('\n');
    const std::string line = lowered(trimmed(std::string_view(text).substr(0, end)));
    const auto* const kind =
        std::ranges::find_if(kKinds, [&](std::string_view name) { return line == "[!" + std::string(name) + "]"; });
    const bool isAllThereIs = end == std::string::npos || end + 1 >= text.size();
    if (kind == kKinds.end() || (isAllThereIs && tree_[first].next == kNoNode)) {
        return;
    }
    tree_[quote].alert = *kind;
    if (isAllThereIs) {
        tree_.remove(first);
    } else {
        content = content.slice(end + 1, text.size());
        tree_[first].source.start = content.source(0, 1).start;
    }
}

} // namespace transom::markdown
