#include "InlineReader.h"

#include "Entities.h"
#include "Letters.h"
#include "Links.h"
#include "TransomCore/Characters.h"

#include <algorithm>
#include <array>
#include <optional>
#include <utility>

namespace transom::markdown {

namespace {

char32_t characterBefore(std::string_view text, std::size_t offset) {
    if (offset == 0) {
        return U'\n';
    }
    std::size_t start = offset - 1;
    while (start > 0 && offset - start < 4 && (static_cast<unsigned char>(text[start]) & 0xC0U) == 0x80U) {
        --start;
    }
    return decodeUtf8(text.data() + start, static_cast<std::int64_t>(offset - start)).character;
}

char32_t characterAfter(std::string_view text, std::size_t offset) {
    return offset < text.size()
               ? decodeUtf8(text.data() + offset, static_cast<std::int64_t>(text.size() - offset)).character
               : U'\n';
}

bool isSchemeCharacter(char character) {
    return isLetterOrDigit(character) || character == '+' || character == '.' || character == '-';
}

// Whether what's between `<` and `>` is an address, such as `https://example.com`.
bool isAddress(std::string_view text) {
    std::size_t colon = 0;
    while (colon < text.size() && isSchemeCharacter(text[colon])) {
        ++colon;
    }
    return colon >= 2 && colon <= 32 && isLetter(text[0]) && colon < text.size() && text[colon] == ':' &&
           std::ranges::none_of(text, [](char character) { return static_cast<unsigned char>(character) <= ' '; });
}

bool isEmail(std::string_view text) {
    const std::size_t sign = text.find('@');
    if (sign == 0 || sign == std::string_view::npos || sign + 1 >= text.size()) {
        return false;
    }
    const bool isNameValid = std::ranges::all_of(text.substr(0, sign), [](char character) {
        return isLetterOrDigit(character) ||
               std::string_view(".!#$%&'*+/=?^_`{|}~-").find(character) != std::string_view::npos;
    });
    std::string_view domain = text.substr(sign + 1);
    while (isNameValid) {
        const std::size_t dot = std::min(domain.find('.'), domain.size());
        const std::string_view label = domain.substr(0, dot);
        constexpr std::size_t kLongest = 63;
        if (label.empty() || label.size() > kLongest || label.front() == '-' || label.back() == '-' ||
            !std::ranges::all_of(label,
                                 [](char character) { return isLetterOrDigit(character) || character == '-'; })) {
            return false;
        }
        if (dot == domain.size()) {
            return true;
        }
        domain.remove_prefix(dot + 1);
    }
    return false;
}

} // namespace

InlineReader::InlineReader(Tree& tree, NodeId block, const Extensions& extensions)
    : tree_(tree), block_(block), extensions_(extensions), content_(std::move(tree[block].content)),
      text_(trimmed(content_.text())), html_({}) {
    // Read from a slice that has no spaces around it, so an offset in one is an offset in the other.
    if (text_.size() != content_.size() && !text_.empty()) {
        const auto start = static_cast<std::size_t>(text_.data() - content_.text().data());
        content_ = content_.slice(start, start + text_.size());
        text_ = content_.text();
    }
    html_ = HtmlScanner(text_);
}

void InlineReader::read() {
    while (offset_ < text_.size()) {
        readNext();
    }
    matchMarks(-1);
    if (extensions_.autolinks) {
        linkPlainText(block_);
    }
}

NodeId InlineReader::addNode(NodeKind kind, std::size_t start, std::size_t end) {
    const NodeId id = tree_.add(kind);
    tree_.append(block_, id);
    tree_[id].source = content_.source(start, end);
    return id;
}

// The last of the nodes it takes, which is more than one when the text is from more than one place.
NodeId InlineReader::addText(std::size_t start, std::size_t end) {
    NodeId last = kNoNode;
    for (const MappedText::Piece& piece : content_.pieces(start, end)) {
        last = tree_.add(NodeKind::Text);
        tree_.append(block_, last);
        Node& node = tree_[last];
        node.literal = piece.text;
        node.source = piece.source;
        node.isVerbatim = piece.isVerbatim;
    }
    return last;
}

void InlineReader::readNext() {
    switch (at(offset_)) {
    case '\n':
        readNewline();
        return;
    case '\\':
        readBackslash();
        return;
    case '`':
        readCode();
        return;
    case '*':
    case '_':
        readMarks();
        return;
    case '[':
        openBracket(false);
        return;
    case '!':
        if (at(offset_ + 1) == '[') {
            openBracket(true);
            return;
        }
        break;
    case ']':
        closeBracket();
        return;
    case '<':
        readAngle();
        return;
    case '&':
        readEntity();
        return;
    default:
        break;
    }
    if (at(offset_) == '~' && extensions_.strikethrough) {
        readMarks();
        return;
    }
    if (!readWebAddress()) {
        readText();
    }
}

// As far as nothing in it can mean something else.
void InlineReader::readText() {
    std::size_t end = offset_ + 1;
    while (end < text_.size() && std::string_view("\n\\`*_[!]<&~").find(text_[end]) == std::string_view::npos) {
        if (extensions_.autolinks && isLetter(text_[end]) && !isLetterOrDigit(text_[end - 1]) &&
            std::string_view("hHwfF").find(text_[end]) != std::string_view::npos) {
            break;
        }
        ++end;
    }
    addText(offset_, end);
    offset_ = end;
}

void InlineReader::readNewline() {
    // The spaces at the end of a line say what kind of break it is, and never show.
    std::size_t spaces = 0;
    while (spaces < offset_ && text_[offset_ - spaces - 1] == ' ') {
        ++spaces;
    }
    for (std::size_t left = spaces; left > 0;) {
        const NodeId last = tree_[block_].lastChild;
        if (last == kNoNode || tree_[last].kind != NodeKind::Text) {
            break;
        }
        Node& node = tree_[last];
        const std::size_t cut = std::min(left, node.literal.size());
        if (!std::string_view(node.literal).substr(node.literal.size() - cut).ends_with(' ')) {
            break;
        }
        left -= cut;
        node.literal.resize(node.literal.size() - cut);
        node.source.end = node.source.end - (node.isVerbatim ? static_cast<std::int64_t>(cut) : 0);
        if (node.literal.empty()) {
            tree_.remove(last);
        }
    }
    addNode(spaces >= 2 ? NodeKind::HardBreak : NodeKind::SoftBreak, offset_ - spaces, offset_ + 1);
    ++offset_;
    while (at(offset_) == ' ') {
        ++offset_;
    }
}

void InlineReader::readBackslash() {
    const char next = at(offset_ + 1);
    if (next == '\n') {
        addNode(NodeKind::HardBreak, offset_, offset_ + 2);
        offset_ += 2;
        while (at(offset_) == ' ') {
            ++offset_;
        }
    } else if (isAsciiPunctuation(next)) {
        const NodeId id = addNode(NodeKind::Text, offset_, offset_ + 2);
        tree_[id].literal = next;
        tree_[id].isVerbatim = false;
        offset_ += 2;
    } else {
        addText(offset_, offset_ + 1);
        ++offset_;
    }
}

void InlineReader::readCode() {
    const auto runEnd = [&](std::size_t from) { return std::min(text_.find_first_not_of('`', from), text_.size()); };
    const std::size_t start = runEnd(offset_);
    const std::size_t length = start - offset_;
    const auto none = noCode_.find(length);
    std::size_t end =
        none != noCode_.end() && offset_ >= none->second ? std::string_view::npos : text_.find('`', start);
    while (end != std::string_view::npos && runEnd(end) - end != length) {
        end = text_.find('`', runEnd(end));
    }
    if (end == std::string_view::npos) {
        noCode_.try_emplace(length, offset_);
        addText(offset_, start);
        offset_ = start;
        return;
    }
    std::size_t first = start;
    std::size_t last = end;
    const auto isEdge = [&](std::size_t offset) { return text_[offset] == ' ' || text_[offset] == '\n'; };
    if (last - first >= 2 && isEdge(first) && isEdge(last - 1) && !isBlank(text_.substr(first, last - first))) {
        ++first;
        --last;
    }
    const NodeId id = addNode(NodeKind::CodeSpan, offset_, end + length);
    tree_[id].content = content_.slice(first, last);
    offset_ = end + length;
}

void InlineReader::readEntity() {
    const auto entity = entityAt(text_.substr(offset_));
    if (!entity) {
        addText(offset_, offset_ + 1);
        ++offset_;
        return;
    }
    const NodeId id = addNode(NodeKind::Text, offset_, offset_ + entity->length);
    tree_[id].literal = entity->text;
    tree_[id].isVerbatim = false;
    offset_ += entity->length;
}

// An address or a tag.
void InlineReader::readAngle() {
    constexpr std::size_t kLongestAddress = 4000;
    const std::size_t close = text_.substr(offset_, kLongestAddress).find('>');
    if (close != std::string_view::npos) {
        const std::string_view inside = text_.substr(offset_ + 1, close - 1);
        const bool isMail = isEmail(inside);
        if (isMail || isAddress(inside)) {
            const NodeId link = addNode(NodeKind::Link, offset_, offset_ + close + 1);
            tree_[link].literal = (isMail ? "mailto:" : "") + std::string(inside);
            tree_.append(link, addText(offset_ + 1, offset_ + close));
            offset_ += close + 1;
            return;
        }
    }
    const std::size_t length = html_.lengthAt(offset_);
    if (length == 0) {
        addText(offset_, offset_ + 1);
        ++offset_;
        return;
    }
    const NodeId id = addNode(NodeKind::Html, offset_, offset_ + length);
    tree_[id].content = content_.slice(offset_, offset_ + length);
    offset_ += length;
}

// MARK: Emphasis

void InlineReader::readMarks() {
    const char character = text_[offset_];
    const std::size_t end = std::min(text_.find_first_not_of(character, offset_), text_.size());
    const std::size_t count = end - offset_;
    const char32_t before = characterBefore(text_, offset_);
    const char32_t after = characterAfter(text_, end);
    const bool isSpaceBefore = isUnicodeSpace(before);
    const bool isSpaceAfter = isUnicodeSpace(after);
    const bool isPunctuationBefore = isPunctuation(before);
    const bool isPunctuationAfter = isPunctuation(after);
    const bool isLeft = !isSpaceAfter && (!isPunctuationAfter || isSpaceBefore || isPunctuationBefore);
    const bool isRight = !isSpaceBefore && (!isPunctuationBefore || isSpaceAfter || isPunctuationAfter);

    const NodeId node = addText(offset_, end);
    offset_ = end;
    Mark mark{.node = node, .character = character, .count = count, .originalCount = count};
    mark.canOpen = isLeft && (character != '_' || !isRight || isPunctuationBefore);
    mark.canClose = isRight && (character != '_' || !isLeft || isPunctuationAfter);
    if (character == '~' && count > 2) {
        return;
    }
    mark.previous = lastMark_;
    marks_.push_back(mark);
    const int index = static_cast<int>(marks_.size()) - 1;
    if (lastMark_ >= 0) {
        marks_[static_cast<std::size_t>(lastMark_)].next = index;
    }
    lastMark_ = index;
}

void InlineReader::removeMark(int index) {
    const Mark mark = marks_[static_cast<std::size_t>(index)];
    if (mark.previous >= 0) {
        marks_[static_cast<std::size_t>(mark.previous)].next = mark.next;
    }
    if (mark.next >= 0) {
        marks_[static_cast<std::size_t>(mark.next)].previous = mark.previous;
    } else {
        lastMark_ = mark.previous;
    }
}

// Turns the pairs after `bottom` into emphasis, from the first that closes on.
void InlineReader::matchMarks(int bottom) {
    const auto mark = [&](int index) -> Mark& { return marks_[static_cast<std::size_t>(index)]; };
    // Below these, nothing opens what a kind of closer closes. The kind is its character, its length by three, and
    // whether it can also open.
    std::map<int, int> noOpenerBelow;
    const auto kindOf = [](const Mark& closer) {
        const auto length = static_cast<int>(closer.character == '~' ? closer.count : closer.originalCount % 3);
        return (static_cast<int>(closer.character) * 8) + (length * 2) + (closer.canOpen ? 1 : 0);
    };

    int closer = lastMark_;
    if (closer == bottom) {
        return;
    }
    while (mark(closer).previous != bottom) {
        closer = mark(closer).previous;
    }
    while (closer >= 0) {
        if (!mark(closer).canClose) {
            closer = mark(closer).next;
            continue;
        }
        const int kind = kindOf(mark(closer));
        const auto known = noOpenerBelow.find(kind);
        const int lowest = known == noOpenerBelow.end() ? bottom : std::max(known->second, bottom);
        int opener = mark(closer).previous;
        bool isFound = false;
        while (opener > lowest) {
            const Mark& candidate = mark(opener);
            const Mark& closing = mark(closer);
            const bool isOdd = (closing.canOpen || candidate.canClose) && closing.originalCount % 3 != 0 &&
                               (candidate.originalCount + closing.originalCount) % 3 == 0;
            isFound = candidate.character == closing.character && candidate.canOpen &&
                      (closing.character == '~' ? candidate.count == closing.count : !isOdd);
            if (isFound) {
                break;
            }
            opener = candidate.previous;
        }
        if (isFound) {
            closer = matchPair(opener, closer);
            continue;
        }
        const int next = mark(closer).next;
        noOpenerBelow[kind] = mark(closer).previous;
        if (!mark(closer).canOpen) {
            removeMark(closer);
        }
        closer = next;
    }
    while (lastMark_ > bottom) {
        removeMark(lastMark_);
    }
}

// Returns the mark to go on with.
int InlineReader::matchPair(int openerIndex, int closerIndex) {
    Mark& opener = marks_[static_cast<std::size_t>(openerIndex)];
    Mark& closer = marks_[static_cast<std::size_t>(closerIndex)];
    std::size_t used = closer.count >= 2 && opener.count >= 2 ? 2 : 1;
    NodeKind kind = used == 2 ? NodeKind::Strong : NodeKind::Emphasis;
    if (closer.character == '~') {
        used = closer.count;
        kind = NodeKind::Strikethrough;
    }
    const auto usedBytes = static_cast<std::int64_t>(used);
    const NodeId added = tree_.add(kind);
    Node& first = tree_[opener.node];
    Node& last = tree_[closer.node];
    tree_[added].source = {.start = first.source.end - usedBytes, .end = last.source.start + usedBytes};
    opener.count -= used;
    closer.count -= used;
    first.literal.resize(first.literal.size() - used);
    first.source.end = first.source.end - usedBytes;
    last.literal.resize(last.literal.size() - used);
    last.source.start = last.source.start + usedBytes;

    NodeId inside = first.next;
    while (inside != kNoNode && inside != closer.node) {
        const NodeId next = tree_[inside].next;
        tree_.append(added, inside);
        inside = next;
    }
    tree_.insertAfter(opener.node, added);
    while (closer.previous != openerIndex) {
        removeMark(closer.previous);
    }
    if (opener.count == 0) {
        tree_.remove(opener.node);
        removeMark(openerIndex);
    }
    if (closer.count > 0) {
        return closerIndex;
    }
    tree_.remove(closer.node);
    const int next = closer.next;
    removeMark(closerIndex);
    return next;
}

// MARK: Links

void InlineReader::openBracket(bool isImage) {
    const std::size_t length = isImage ? 2 : 1;
    if (!brackets_.empty()) {
        brackets_.back().hasBracketAfter = true;
    }
    const NodeId node = addText(offset_, offset_ + length);
    offset_ += length;
    brackets_.push_back({.node = node, .mark = lastMark_, .textStart = offset_, .isImage = isImage});
}

void InlineReader::closeBracket() {
    const std::size_t end = offset_;
    ++offset_;
    if (brackets_.empty()) {
        addText(end, offset_);
        return;
    }
    const Bracket bracket = brackets_.back();
    if (!bracket.isActive) {
        brackets_.pop_back();
        addText(end, offset_);
        return;
    }
    if (const auto link = linkEnd(text_.substr(offset_))) {
        offset_ += link->length;
        finishLink(bracket, link->address, link->title);
        return;
    }
    if (closeFootnote(bracket)) {
        return;
    }
    // By the label after it, or its own text as one.
    const std::size_t length = linkLabelLength(text_.substr(offset_));
    std::string label;
    if (length > 2) {
        label = normalizedLabel(text_.substr(offset_ + 1, length - 2));
    } else if (!bracket.hasBracketAfter) {
        constexpr std::size_t kLongestLabel = 1000;
        const std::string_view text = text_.substr(bracket.textStart, end - bracket.textStart);
        label = text.size() > kLongestLabel ? "" : normalizedLabel(text);
    }
    const auto reference = label.empty() ? tree_.references.end() : tree_.references.find(label);
    if (reference == tree_.references.end()) {
        brackets_.pop_back();
        addText(end, end + 1);
        return;
    }
    offset_ += length;
    finishLink(bracket, reference->second.address, reference->second.title);
}

// A reference such as `[^1]`, when there's a footnote for it.
bool InlineReader::closeFootnote(const Bracket& bracket) {
    if (!extensions_.footnotes || at(bracket.textStart) != '^') {
        return false;
    }
    const std::size_t end = offset_ - 1;
    const std::string label =
        normalizedLabel(text_.substr(bracket.textStart + 1, end - std::min(end, bracket.textStart + 1)));
    const auto footnote = tree_.footnotes.find(label);
    if (footnote == tree_.footnotes.end()) {
        return false;
    }
    Node& note = tree_[footnote->second];
    if (note.number == 0) {
        tree_.usedFootnotes.push_back(footnote->second);
        note.number = static_cast<int>(tree_.usedFootnotes.size());
    }
    const int number = note.number;
    const int referenceNumber = ++note.referenceNumber;
    while (lastMark_ > bracket.mark) {
        removeMark(lastMark_);
    }
    for (NodeId node = tree_[bracket.node].next; node != kNoNode;) {
        const NodeId next = tree_[node].next;
        tree_.remove(node);
        node = next;
    }
    if (bracket.isImage) {
        Node& mark = tree_[bracket.node];
        mark.literal = "!";
        mark.source.end = mark.source.start + 1;
    } else {
        tree_.remove(bracket.node);
    }
    const NodeId id = addNode(NodeKind::FootnoteReference, bracket.textStart - 1, offset_);
    tree_[id].label = label;
    tree_[id].number = number;
    tree_[id].referenceNumber = referenceNumber;
    brackets_.pop_back();
    return true;
}

void InlineReader::finishLink(const Bracket& bracket, const std::string& address, const std::string& title) {
    const std::size_t start = bracket.textStart - (bracket.isImage ? 2 : 1);
    matchMarks(bracket.mark);
    const NodeId link = tree_.add(bracket.isImage ? NodeKind::Image : NodeKind::Link);
    tree_[link].source = content_.source(start, offset_);
    tree_[link].literal = address;
    tree_[link].title = title;
    for (NodeId node = tree_[bracket.node].next; node != kNoNode;) {
        const NodeId next = tree_[node].next;
        tree_.append(link, node);
        node = next;
    }
    tree_.append(block_, link);
    tree_.remove(bracket.node);
    brackets_.pop_back();
    if (!bracket.isImage) {
        // A link has no other links in it.
        for (Bracket& outer : brackets_) {
            outer.isActive = outer.isActive && outer.isImage;
        }
    }
}

// MARK: Addresses in plain text

NodeId InlineReader::addLink(NodeId node, std::string address) {
    const NodeId link = tree_.add(NodeKind::Link);
    tree_[link].literal = std::move(address);
    tree_[link].source = tree_[node].source;
    tree_.insertAfter(node, link);
    tree_.append(link, node);
    return link;
}

bool InlineReader::readWebAddress() {
    // In brackets, it may be the text of a link, and is looked for again once they aren't one.
    if (!extensions_.autolinks || !brackets_.empty()) {
        return false;
    }
    const std::string_view rest = text_.substr(offset_);
    const char before = offset_ == 0 ? '\n' : text_[offset_ - 1];
    std::size_t length = isLetter(before) ? 0 : webAddressLength(rest);
    const bool hasScheme = length > 0;
    if (length == 0 && (isSpace(before) || std::string_view("*_~(").find(before) != std::string_view::npos)) {
        length = wwwAddressLength(rest);
    }
    if (length == 0) {
        return false;
    }
    const NodeId link = addNode(NodeKind::Link, offset_, offset_ + length);
    tree_[link].literal = (hasScheme ? "" : "http://") + std::string(rest.substr(0, length));
    const NodeId end = tree_[block_].lastChild;
    addText(offset_, offset_ + length);
    for (NodeId node = tree_[end].next; node != kNoNode;) {
        const NodeId next = tree_[node].next;
        tree_.append(link, node);
        node = next;
    }
    offset_ += length;
    return true;
}

void InlineReader::linkPlainText(NodeId parent) {
    // Every text that isn't in a link or an image, with those that follow each other in the file as one.
    std::vector<std::vector<NodeId>> runs;
    int linkDepth = 0;
    NodeId last = kNoNode;
    tree_.walk(parent, [&](NodeId id, bool isEntering) {
        const Node& node = tree_[id];
        if (node.kind == NodeKind::Link || node.kind == NodeKind::Image) {
            linkDepth += isEntering ? 1 : -1;
        }
        if (!isEntering || node.kind != NodeKind::Text || linkDepth > 0) {
            return;
        }
        if (last != kNoNode && node.previous == last && node.isVerbatim && tree_[last].isVerbatim &&
            tree_[last].source.end == node.source.start) {
            runs.back().push_back(id);
        } else {
            runs.push_back({id});
        }
        last = id;
    });
    for (const std::vector<NodeId>& run : runs) {
        linkAddresses(run);
    }
}

void InlineReader::linkAddresses(const std::vector<NodeId>& run) {
    std::string text;
    for (const NodeId id : run) {
        text += tree_[id].literal;
    }
    struct Found {
        std::size_t start = 0;
        std::size_t end = 0;
        std::string address;
    };
    std::vector<Found> found;
    std::size_t from = 0;
    for (std::size_t offset = 0; offset < text.size(); ++offset) {
        const std::string_view rest = std::string_view(text).substr(offset);
        const char before = offset == 0 ? '\n' : text[offset - 1];
        std::size_t length = 0;
        std::string_view scheme;
        if (rest[0] == '@') {
            if (const auto email = emailAround(text, offset, from)) {
                found.push_back({.start = email->start,
                                 .end = email->end,
                                 .address = (email->hasScheme ? "" : "mailto:") +
                                            text.substr(email->start, email->end - email->start)});
                from = email->end;
                offset = from - 1;
            }
            continue;
        }
        if (std::string_view("hHfF").find(rest[0]) != std::string_view::npos && !isLetter(before)) {
            length = webAddressLength(rest);
        } else if (rest[0] == 'w' &&
                   (isSpace(before) || std::string_view("*_~([").find(before) != std::string_view::npos)) {
            length = wwwAddressLength(rest);
            scheme = "http://";
        }
        if (length > 0) {
            found.push_back({.start = offset,
                             .end = offset + length,
                             .address = std::string(scheme) + text.substr(offset, length)});
            from = offset + length;
            offset = from - 1;
        }
    }
    if (found.empty()) {
        return;
    }
    // One text takes the place of them all, and is then split around the links.
    const std::int64_t source = tree_[run[0]].source.start.value;
    const bool isVerbatim = tree_[run[0]].isVerbatim;
    for (std::size_t index = 1; index < run.size(); ++index) {
        tree_.remove(run[index]);
    }
    NodeId last = run[0];
    const auto add = [&](std::size_t start, std::size_t end) {
        const NodeId id = tree_.add(NodeKind::Text);
        Node& node = tree_[id];
        node.literal = text.substr(start, end - start);
        node.isVerbatim = isVerbatim;
        node.source = {.start = {source + static_cast<std::int64_t>(start)},
                       .end = {source + static_cast<std::int64_t>(end)}};
        tree_.insertAfter(last, id);
        last = id;
        return id;
    };
    std::size_t start = 0;
    for (Found& link : found) {
        if (link.start > start) {
            add(start, link.start);
        }
        last = addLink(add(link.start, link.end), std::move(link.address));
        start = link.end;
    }
    if (start < text.size()) {
        add(start, text.size());
    }
    tree_.remove(run[0]);
}

} // namespace transom::markdown
