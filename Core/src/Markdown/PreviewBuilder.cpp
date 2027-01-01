#include "PreviewBuilder.h"

#include "../Highlighting/Grammar.h"
#include "../Highlighting/SyntaxTree.h"
#include "Letters.h"
#include "TransomCore/Language.h"

#include <algorithm>
#include <array>
#include <charconv>
#include <limits>
#include <optional>
#include <ranges>
#include <utility>

namespace transom {

namespace {

using markdown::HtmlTag;
using markdown::Tag;

// More than any real table has, so that one made to do harm can't ask for any amount of memory.
constexpr std::int32_t kMostColumns = 200;
constexpr std::int32_t kMostRowsSpanned = 1000;
// Code this long is shown without colors.
constexpr std::size_t kLongestHighlighted = 200'000;
// Less for a block that's edited as its code, since all of it is highlighted again for each letter.
constexpr std::size_t kLongestWritten = 50'000;

std::optional<double> number(std::string_view text) {
    text = markdown::trimmed(text);
    double value = 0;
    std::int64_t whole = 0;
    const auto [end, error] = std::from_chars(text.data(), text.data() + text.size(), whole);
    if (error != std::errc{} || whole < 0) {
        return std::nullopt;
    }
    value = static_cast<double>(whole);
    // Whatever follows the whole number, such as `px`, is of no use, apart from a fraction.
    if (end + 1 < text.data() + text.size() && *end == '.') {
        double place = 0.1;
        for (const char* digit = end + 1; digit < text.data() + text.size() && markdown::isDigit(*digit); ++digit) {
            value += place * (*digit - '0');
            place /= 10;
        }
    }
    return value;
}

std::int32_t count(const HtmlTag& tag, std::string_view name, std::int32_t most) {
    const std::string* const text = tag.attribute(name);
    const std::optional<double> value = text == nullptr ? std::nullopt : number(*text);
    return value ? static_cast<std::int32_t>(std::clamp<double>(*value, 1, most)) : 1;
}

PreviewLength length(const HtmlTag& tag, std::string_view name) {
    const std::string* const text = tag.attribute(name);
    const std::optional<double> value = text == nullptr ? std::nullopt : number(*text);
    return value ? PreviewLength{.value = *value, .isPercent = text->find('%') != std::string::npos} : PreviewLength{};
}

std::string valueOf(const HtmlTag& tag, std::string_view name) {
    const std::string* const text = tag.attribute(name);
    return text == nullptr ? "" : *text;
}

std::optional<PreviewAlignment> alignmentOf(const HtmlTag& tag) {
    const std::string name = markdown::lowered(valueOf(tag, "align"));
    if (name == "left") {
        return PreviewAlignment::Left;
    }
    if (name == "center" || name == "middle") {
        return PreviewAlignment::Center;
    }
    return name == "right" ? std::optional(PreviewAlignment::Right) : std::nullopt;
}

PreviewAlert alertNamed(std::string_view name) {
    constexpr std::array<std::string_view, 5> kNames = {"note", "tip", "important", "warning", "caution"};
    const auto* const found = std::ranges::find(kNames, name);
    return static_cast<PreviewAlert>(found == kNames.end() ? 0 : (found - kNames.begin()) + 1);
}

// The first address of a list such as `small.png 1x, large.png 2x`.
std::string firstOf(const std::string& addresses) {
    const std::string_view text = markdown::trimmed(addresses);
    return std::string(text.substr(0, text.find_first_of(" ,\t\n")));
}

PreviewTask taskOf(markdown::TaskState state) {
    switch (state) {
    case markdown::TaskState::Open:
        return PreviewTask::Open;
    case markdown::TaskState::Done:
        return PreviewTask::Done;
    case markdown::TaskState::None:
        break;
    }
    return PreviewTask::None;
}

} // namespace

MarkdownPreview* PreviewBuilder::make(std::vector<Element> elements, const MarkdownPreview* earlier) {
    auto* const preview = new MarkdownPreview();
    PreviewBuilder(std::move(elements), earlier, *preview).build();
    return preview;
}

MarkdownPreview* PreviewBuilder::makeForEditing(std::vector<Element> elements, const MarkdownPreview* earlier,
                                                std::string_view file, const markdown::TypingPlace* place,
                                                ByteOffset cursor) {
    auto* const preview = new MarkdownPreview();
    PreviewBuilder builder(std::move(elements), earlier, *preview);
    builder.file_ = file;
    builder.isForEditing_ = true;
    builder.place_ = place;
    builder.cursor_ = cursor;
    builder.build();
    return preview;
}

void PreviewBuilder::build() {
    addInside(element(0), {});
    closeLeaf();
    if (!preview_.blocks_.empty()) {
        placeNames(static_cast<std::int32_t>(preview_.blocks_.size()) - 1);
    }
    if (isForEditing_) {
        addEmptyLines();
    }
    if (place_ != nullptr) {
        takeOut(*place_);
    }
    addParts();
}

// MARK: Elements

void PreviewBuilder::addInside(const Element& parent, const Context& context) {
    for (std::int32_t child = parent.firstChild; child >= 0; child = element(child).next) {
        add(element(child), context);
    }
}

void PreviewBuilder::add(const Element& element, Context context) {
    context.styles |= element.styles;
    if (element.tag != Tag::Table && element.tag != Tag::Image) {
        context.alignment = alignmentOf(element.html).value_or(context.alignment);
    }
    takeNames(element);
    if (isForEditing_) {
        noteForEditing(element);
    }
    if (context.isCode) {
        // All of it is code already.
        context.styles &= static_cast<std::uint16_t>(~static_cast<unsigned>(PreviewStyle::Code));
    }
    if (context.isCode && markdown::isBlock(element.tag) && element.tag != Tag::Rule) {
        addInside(element, context);
        return;
    }
    switch (element.tag) {
    case Tag::Root:
    case Tag::Inline:
    case Tag::Source:
    case Tag::WrittenCode:
        addInside(element, context);
        return;
    case Tag::Text:
        addText(element, context);
        return;
    case Tag::Code:
        isAtPreStart_ = false;
        context.keepsSpaces = true;
        addInside(element, context);
        return;
    case Tag::Link:
        if (const std::string* const address = element.html.attribute("href")) {
            preview_.links_.push_back({.address = *address, .title = valueOf(element.html, "title")});
            context.link = static_cast<std::int32_t>(preview_.links_.size()) - 1;
        }
        addInside(element, context);
        return;
    case Tag::Break:
        needLeaf(element.source, context);
        space_.isPending = false;
        addRun(PreviewRunKind::Break, "\n", element.source, false, context);
        return;
    case Tag::Image:
        addImage(element, context, {});
        return;
    case Tag::Picture:
        addPicture(element, context);
        return;
    case Tag::Paragraph:
        closeLeaf();
        context.hasSpacing = true;
        addInside(element, context);
        closeLeaf();
        return;
    case Tag::Heading: {
        closeLeaf();
        context.headingLevel = element.level;
        context.hasSpacing = true;
        heading_ = element.origin == markdown::Origin::Markdown ? element.source : ByteRange{};
        const std::size_t before = preview_.blocks_.size();
        addInside(element, context);
        if (preview_.blocks_.size() == before) {
            addEmptyLeaf(element.source.end, context);
        }
        closeLeaf();
        heading_ = {};
        return;
    }
    case Tag::Rule:
        if (context.isCode) {
            return;
        }
        closeLeaf();
        closeBlock(openBlock(PreviewBlockKind::Rule, element.source, context));
        return;
    case Tag::Preformatted:
        addCode(element, context);
        return;
    case Tag::FrontMatter:
        addFrontMatter(element);
        return;
    case Tag::Group:
    case Tag::Term:
    case Tag::Descriptions:
    case Tag::Caption:
        addBlock(PreviewBlockKind::Group, element, context);
        return;
    case Tag::Description:
        addBlock(PreviewBlockKind::Description, element, context);
        return;
    case Tag::Quote:
        addBlock(PreviewBlockKind::Quote, element, context);
        return;
    case Tag::Alert:
        addBlock(PreviewBlockKind::Alert, element, context);
        return;
    case Tag::Details:
        addBlock(PreviewBlockKind::Details, element, context);
        return;
    case Tag::Summary:
        addBlock(PreviewBlockKind::Summary, element, context);
        return;
    case Tag::Footnotes:
        addBlock(PreviewBlockKind::Footnotes, element, context);
        return;
    case Tag::Footnote:
        addBlock(PreviewBlockKind::Footnote, element, context);
        return;
    case Tag::Written:
        addWritten(element, context);
        return;
    case Tag::List:
    case Tag::NumberedList:
        addList(element, context);
        return;
    case Tag::Item:
        addBlock(PreviewBlockKind::Item, element, context);
        return;
    case Tag::Table:
        addTable(element, context);
        return;
    case Tag::TableRow:
    case Tag::TableSection:
    case Tag::TableCell:
        addInside(element, context);
        return;
    }
}

void PreviewBuilder::addBlock(PreviewBlockKind kind, const Element& element, const Context& context) {
    closeLeaf();
    const std::int32_t index = openBlock(kind, element.source, context);
    PreviewBlock& added = block(index);
    added.alert = alertNamed(element.text);
    added.isOpen = element.html.attribute("open") != nullptr;
    added.task = taskOf(element.task);
    added.taskSource = element.taskSource;
    added.number = kind == PreviewBlockKind::Footnote ? element.level : 0;
    if (isForEditing_) {
        noteMark(index, element);
    }
    const std::size_t before = preview_.blocks_.size();
    Context inside = context;
    inside.hasSpacing = false;
    addInside(element, inside);
    closeLeaf();
    // An item always has a line for its bullet.
    if (preview_.blocks_.size() == before && (kind == PreviewBlockKind::Item || kind == PreviewBlockKind::Summary)) {
        addEmptyLeaf(element.source.end, inside);
        closeLeaf();
    }
    closeBlock(index);
}

void PreviewBuilder::addList(const Element& list, const Context& context) {
    closeLeaf();
    const std::int32_t index = openBlock(PreviewBlockKind::List, list.source, context);
    std::int32_t number = 1;
    if (const std::string* const start = list.html.attribute("start")) {
        std::from_chars(start->data(), start->data() + start->size(), number);
    }
    const bool isReversed = list.html.attribute("reversed") != nullptr;
    for (std::int32_t child = list.firstChild; child >= 0; child = element(child).next) {
        const Element& item = element(child);
        const auto added = static_cast<std::int32_t>(preview_.blocks_.size());
        if (item.tag != Tag::Item) {
            add(item, context);
            continue;
        }
        if (const std::string* const value = item.html.attribute("value")) {
            std::from_chars(value->data(), value->data() + value->size(), number);
        }
        add(item, context);
        closeLeaf();
        PreviewBlock& block = this->block(added);
        block.isNumbered = list.tag == Tag::NumberedList;
        block.number = block.isNumbered ? number : 0;
        // A number that's as large as there is stays that.
        constexpr std::int32_t kMost = std::numeric_limits<std::int32_t>::max();
        number = std::clamp(number, 1 - kMost, kMost - 1) + (isReversed ? -1 : 1);
    }
    closeLeaf();
    closeBlock(index);
}

void PreviewBuilder::addTable(const Element& table, const Context& context) {
    closeLeaf();
    std::vector<const Element*> rows;
    const auto collect = [&](const auto& self, const Element& parent, bool isTable) -> void {
        for (std::int32_t child = parent.firstChild; child >= 0; child = element(child).next) {
            const Element& inside = element(child);
            if (inside.tag == Tag::TableRow) {
                rows.push_back(&inside);
            } else if (inside.tag == Tag::TableSection && isTable) {
                self(self, inside, false);
            } else {
                // The caption, and what has no place in a table, which browsers show above it too.
                Context above = context;
                above.alignment = inside.tag == Tag::Caption ? PreviewAlignment::Center : context.alignment;
                add(inside, above);
            }
        }
    };
    collect(collect, table, true);
    closeLeaf();
    if (rows.empty()) {
        return;
    }
    Context outer = context;
    outer.alignment = alignmentOf(table.html).value_or(context.alignment);
    const std::int32_t index = openBlock(PreviewBlockKind::Table, table.source, outer);
    // How many more rows each column is taken up for by a cell above.
    std::vector<std::int32_t> taken;
    std::int32_t rowNumber = 0;
    for (const Element* const row : rows) {
        const std::int32_t rowIndex = openBlock(PreviewBlockKind::Row, row->source, context);
        block(rowIndex).row = rowNumber;
        std::int32_t column = 0;
        Context inRow = context;
        inRow.alignment = alignmentOf(row->html).value_or(context.alignment);
        for (std::int32_t child = row->firstChild; child >= 0; child = element(child).next) {
            const Element& cell = element(child);
            if (cell.tag != Tag::TableCell) {
                continue;
            }
            const auto isTaken = [&] {
                return column < std::ssize(taken) && taken[static_cast<std::size_t>(column)] > 0;
            };
            while (isTaken()) {
                ++column;
            }
            if (column >= kMostColumns) {
                break;
            }
            const std::int32_t columns = std::min(count(cell.html, "colspan", kMostColumns), kMostColumns - column);
            const std::int32_t height = count(cell.html, "rowspan", kMostRowsSpanned);
            taken.resize(std::max(taken.size(), static_cast<std::size_t>(column + columns)));
            std::fill_n(taken.begin() + column, columns, height);

            Context inCell = inRow;
            if (cell.isHeader) {
                inCell.styles |= static_cast<std::uint16_t>(PreviewStyle::Bold);
                inCell.alignment =
                    inRow.alignment == PreviewAlignment::None ? PreviewAlignment::Center : inRow.alignment;
            }
            inCell.alignment = alignmentOf(cell.html).value_or(inCell.alignment);
            const std::int32_t cellIndex = openBlock(PreviewBlockKind::Cell, cell.source, inCell);
            takeNames(cell);
            block(cellIndex).row = rowNumber;
            block(cellIndex).column = column;
            block(cellIndex).rows = height;
            block(cellIndex).columns = columns;
            block(cellIndex).isHeader = cell.isHeader;
            isInCell_ = true;
            isInHtml_ = cell.origin != markdown::Origin::Markdown;
            addInside(cell, inCell);
            closeLeaf();
            if (block(cellIndex).end == cellIndex && std::ssize(preview_.blocks_) == cellIndex + 1) {
                addEmptyLeaf(cell.source.end, inCell);
                closeLeaf();
            }
            isInCell_ = false;
            closeBlock(cellIndex);
            column += columns;
        }
        for (std::int32_t& left : taken) {
            left = std::max(left - 1, 0);
        }
        closeBlock(rowIndex);
        ++rowNumber;
    }
    closeBlock(index);
    block(index).rows = rowNumber;
    block(index).columns = static_cast<std::int32_t>(taken.size());
    // A cell never reaches past the last row.
    for (std::int32_t cell = index + 1; cell < block(index).end; ++cell) {
        PreviewBlock& found = block(cell);
        if (found.kind == PreviewBlockKind::Table) {
            cell = found.end - 1;
        } else if (found.kind == PreviewBlockKind::Cell) {
            found.rows = std::min(found.rows, rowNumber - found.row);
        }
    }
}

void PreviewBuilder::addCode(const Element& element, const Context& context) {
    closeLeaf();
    Context inside = context;
    inside.isCode = true;
    inside.keepsSpaces = true;
    const std::int32_t index = openBlock(PreviewBlockKind::Code, element.source, inside);
    leaf_ = index;
    // One from Markdown says its language, if only that there is none.
    isAtPreStart_ = element.html.attribute("lang") == nullptr;
    addInside(element, inside);
    isAtPreStart_ = false;
    leaf_ = -1;
    // An empty first line has a place of its own, once what ends it is cut.
    const ByteOffset text = block(index).runCount > 0
                                ? preview_.runs_[static_cast<std::size_t>(block(index).firstRun)].source.start
                                : ByteOffset{-1};
    cutLastNewline(index);
    std::string language = valueOf(element.html, "lang");
    if (language.empty() && element.firstChild >= 0) {
        // As other renderers write it.
        const std::string classes = valueOf(this->element(element.firstChild).html, "class");
        constexpr std::string_view kStart = "language-";
        if (classes.starts_with(kStart)) {
            language = classes.substr(kStart.size(), classes.find(' ') - kStart.size());
        }
    }
    highlight(index, language);
    if (isForEditing_ && element.origin == markdown::Origin::Markdown) {
        addFences(index, element, text);
    }
    closeBlock(index);
}

// What's after it is a line only when there's something on it.
void PreviewBuilder::cutLastNewline(std::int32_t index) {
    if (block(index).runCount == 0) {
        return;
    }
    PreviewRun& last = preview_.runs_.back();
    if (last.textLength > 0 && preview_.text_.back() == '\n') {
        preview_.text_.pop_back();
        --last.textLength;
        last.source.end = last.isVerbatim ? last.source.end - 1 : last.source.start;
    }
    if (last.textLength == 0) {
        preview_.runs_.pop_back();
        --block(index).runCount;
    }
}

void PreviewBuilder::addFrontMatter(const Element& element) {
    Context inside;
    inside.keepsSpaces = true;
    inside.isCode = true;
    const std::int32_t index = openBlock(PreviewBlockKind::FrontMatter, element.source, inside);
    leaf_ = index;
    addInside(element, inside);
    leaf_ = -1;
    cutLastNewline(index);
    highlight(index, "yaml");
    if (isForEditing_) {
        addFrontMatterFences(index, element);
    }
    closeBlock(index);
}

// The code comes first, and then what it looks like.
void PreviewBuilder::addWritten(const Element& element, const Context& context) {
    closeLeaf();
    Context inside = context;
    inside.isCode = true;
    inside.keepsSpaces = true;
    const std::int32_t index = openBlock(PreviewBlockKind::Written, element.source, inside);
    leaf_ = index;
    const Element& code = this->element(element.firstChild);
    addInside(code, inside);
    leaf_ = -1;
    if (std::cmp_less_equal(element.source.length(), kLongestWritten)) {
        highlight(index, "markdown");
    }
    for (std::int32_t child = code.next; child >= 0; child = this->element(child).next) {
        add(this->element(child), context);
    }
    closeLeaf();
    closeBlock(index);
    PreviewBlock& added = block(index);
    added.isChosen = element.isChosen;
    const auto holds = preview_.blocks_ | std::views::drop(index + 1);
    if (std::ranges::all_of(holds, [](const PreviewBlock& each) { return each.kind == PreviewBlockKind::Group; })) {
        const bool isKnown = element.hidden != PreviewHidden::None;
        added.hidden = isKnown ? element.hidden : PreviewHidden::Html;
        added.hiddenCount = isKnown ? element.level : 1;
    }
}

// MARK: Text

void PreviewBuilder::addText(const Element& element, const Context& context) {
    const std::string_view text = element.text;
    const auto sourceOf = [&](std::size_t start, std::size_t end) -> ByteRange {
        if (!element.isVerbatim) {
            return element.source;
        }
        return {.start = element.source.start + static_cast<std::int64_t>(start),
                .end = element.source.start + static_cast<std::int64_t>(end)};
    };
    if (context.isCode) {
        addCodeText(element, context);
        return;
    }
    if (context.keepsSpaces) {
        needLeaf(element.source, context);
        flushSpace();
        std::size_t start = 0;
        for (std::size_t end = 0; start < text.size(); start = end + 1) {
            end = std::min(text.find('\n', start), text.size());
            if (end > start) {
                addRun(PreviewRunKind::Text, text.substr(start, end - start), sourceOf(start, end), element.isVerbatim,
                       context);
            }
            if (end < text.size()) {
                addRun(PreviewRunKind::Text, " ", sourceOf(end, end + 1), false, context);
            }
        }
        return;
    }
    constexpr std::string_view kSpaces = " \t\n\r\f\v";
    for (std::size_t offset = 0; offset < text.size();) {
        if (markdown::isSpace(text[offset])) {
            if (leaf_ >= 0 && hasText_ && !space_.isPending) {
                space_ = {.isPending = true,
                          .source = sourceOf(offset, offset + 1),
                          .isVerbatim = element.isVerbatim && text[offset] == ' ',
                          .context = context};
            }
            offset = std::min(text.find_first_not_of(kSpaces, offset), text.size());
            continue;
        }
        const std::size_t end = std::min(text.find_first_of(kSpaces, offset), text.size());
        needLeaf(sourceOf(offset, end), context);
        flushSpace();
        addRun(PreviewRunKind::Text, text.substr(offset, end - offset), sourceOf(offset, end), element.isVerbatim,
               context);
        offset = end;
    }
}

void PreviewBuilder::addCodeText(const Element& element, const Context& context) {
    std::string_view text = element.text;
    ByteRange source = element.source;
    // As in HTML, the newline right after `<pre>` is no line of its own.
    if (isAtPreStart_ && text.starts_with('\n')) {
        text.remove_prefix(1);
        source.start = element.isVerbatim ? source.start + 1 : source.end;
    }
    isAtPreStart_ = false;
    if (!text.empty()) {
        addRun(PreviewRunKind::Text, text, source, element.isVerbatim, context);
    }
}

void PreviewBuilder::flushSpace() {
    if (space_.isPending) {
        space_.isPending = false;
        addRun(PreviewRunKind::Text, " ", space_.source, space_.isVerbatim, space_.context);
    }
}

void PreviewBuilder::addImage(const Element& element, const Context& context, const PreviewImage& image) {
    PreviewImage added = image;
    added.address = added.address.empty() ? valueOf(element.html, "src") : added.address;
    added.description = valueOf(element.html, "alt");
    added.title = valueOf(element.html, "title");
    added.width = length(element.html, "width");
    added.height = length(element.html, "height");
    preview_.images_.push_back(std::move(added));
    needLeaf(element.source, context);
    flushSpace();
    // What stands for an image in text on every platform.
    addRun(PreviewRunKind::Image, "\uFFFC", element.source, false, context);
    preview_.runs_.back().image = static_cast<std::int32_t>(preview_.images_.size()) - 1;
}

void PreviewBuilder::addPicture(const Element& element, const Context& context) {
    PreviewImage image;
    const Element* shown = nullptr;
    for (std::int32_t child = element.firstChild; child >= 0; child = this->element(child).next) {
        const Element& inside = this->element(child);
        if (inside.tag == Tag::Image) {
            shown = &inside;
        } else if (inside.tag == Tag::Source) {
            const std::string media = markdown::lowered(valueOf(inside.html, "media"));
            std::string address = firstOf(valueOf(inside.html, "srcset"));
            if (media.find("prefers-color-scheme") == std::string::npos) {
                continue;
            }
            if (media.find("dark") != std::string::npos) {
                image.darkAddress = image.darkAddress.empty() ? std::move(address) : image.darkAddress;
            } else if (image.address.empty()) {
                image.address = std::move(address);
            }
        } else {
            add(inside, context);
        }
    }
    if (shown != nullptr) {
        Context inside = context;
        takeNames(*shown);
        addImage(*shown, inside, image);
    }
}

// MARK: Blocks and runs

std::int32_t PreviewBuilder::openBlock(PreviewBlockKind kind, ByteRange source, const Context& context) {
    const auto index = static_cast<std::int32_t>(preview_.blocks_.size());
    PreviewBlock added;
    added.kind = kind;
    added.end = index;
    added.source = source;
    added.firstRun = static_cast<std::int32_t>(preview_.runs_.size());
    added.alignment = context.alignment;
    added.hasSpacing = context.hasSpacing;
    preview_.blocks_.push_back(added);
    placeNames(index);
    return index;
}

void PreviewBuilder::closeBlock(std::int32_t index) {
    const auto end = static_cast<std::int32_t>(preview_.blocks_.size());
    PreviewBlock& closed = block(index);
    closed.end = end;
    // It reaches as far as what's inside it, which a tag that was never closed doesn't say.
    for (std::int32_t inside = index + 1; inside < end; inside = block(inside).end) {
        const ByteRange source = block(inside).source;
        closed.source.start = closed.source.end.value == 0 ? source.start : std::min(closed.source.start, source.start);
        closed.source.end = std::max(closed.source.end, source.end);
    }
}

// Starts a paragraph or a heading for what comes next, unless there's one already.
void PreviewBuilder::needLeaf(ByteRange source, const Context& context) {
    if (leaf_ >= 0) {
        return;
    }
    const auto kind = context.headingLevel > 0 ? PreviewBlockKind::Heading : PreviewBlockKind::Paragraph;
    leaf_ = openBlock(kind, source, context);
    block(leaf_).level = context.headingLevel;
    hasText_ = false;
    space_.isPending = false;
}

void PreviewBuilder::addEmptyLeaf(ByteOffset place, const Context& context) {
    needLeaf({.start = place, .end = place}, context);
}

void PreviewBuilder::closeLeaf() {
    if (leaf_ < 0) {
        spans_.clear();
        return;
    }
    const std::int32_t index = std::exchange(leaf_, -1);
    space_.isPending = false;
    closeBlock(index);
    const PreviewBlock& closed = block(index);
    // A break at the end has nothing after it to break before, unless something is typed there.
    if (closed.runCount > 1 && preview_.runs_.back().kind == PreviewRunKind::Break && (!isForEditing_ || isInHtml_)) {
        preview_.runs_.pop_back();
        --block(index).runCount;
    }
    if (closed.kind == PreviewBlockKind::Heading) {
        nameHeading(index);
    }
    if (isForEditing_ && !isInHtml_) {
        coverLeaf(index);
    }
    spans_.clear();
}

void PreviewBuilder::addRun(PreviewRunKind kind, std::string_view text, ByteRange source, bool isVerbatim,
                            const Context& context) {
    PreviewBlock& leaf = block(leaf_);
    leaf.source.start =
        leaf.runCount == 0 && !context.isCode ? source.start : std::min(leaf.source.start, source.start);
    leaf.source.end = std::max(leaf.source.end, source.end);
    hasText_ = kind != PreviewRunKind::Break;
    const auto start = static_cast<std::int64_t>(preview_.text_.size());
    preview_.text_ += text;
    if (leaf.runCount > 0 && kind == PreviewRunKind::Text) {
        PreviewRun& last = preview_.runs_.back();
        if (last.kind == kind && last.styles == context.styles && last.link == context.link && last.isVerbatim &&
            isVerbatim && last.source.end == source.start) {
            last.textLength += static_cast<std::int64_t>(text.size());
            last.source.end = source.end;
            return;
        }
    }
    PreviewRun run;
    run.kind = kind;
    run.styles = context.styles;
    run.isVerbatim = isVerbatim;
    run.source = source;
    run.textStart = start;
    run.textLength = static_cast<std::int64_t>(text.size());
    run.link = context.link;
    preview_.runs_.push_back(run);
    ++leaf.runCount;
}

// MARK: Names that links go to

void PreviewBuilder::takeNames(const Element& element) {
    for (const std::string_view attribute : {"id", "name"}) {
        const std::string* const name = element.html.attribute(attribute);
        if (name != nullptr && !name->empty()) {
            waitingNames_.push_back(*name);
        }
    }
    if (!waitingNames_.empty() && leaf_ >= 0) {
        placeNames(leaf_);
    }
}

void PreviewBuilder::placeNames(std::int32_t index) {
    for (std::string& name : waitingNames_) {
        preview_.names_.try_emplace(std::move(name), index);
    }
    waitingNames_.clear();
}

void PreviewBuilder::nameHeading(std::int32_t index) {
    const PreviewBlock& heading = block(index);
    std::string text;
    for (std::int32_t run = heading.firstRun; run < heading.firstRun + heading.runCount; ++run) {
        const PreviewRun& found = preview_.runs_[static_cast<std::size_t>(run)];
        if (found.kind == PreviewRunKind::Text) {
            text += std::string_view(preview_.text_)
                        .substr(static_cast<std::size_t>(found.textStart), static_cast<std::size_t>(found.textLength));
        }
    }
    std::string name = markdown::headingAnchor(text);
    if (const int before = headingNames_[name]++; before > 0) {
        name += "-" + std::to_string(before);
    }
    preview_.names_.try_emplace(std::move(name), index);
}

// MARK: Code

// Splits a block's runs where the style of its code changes.
void PreviewBuilder::highlight(std::int32_t index, const std::string& language) {
    PreviewBlock& code = block(index);
    const auto grammar = grammarNamed(language);
    if (!grammar || code.runCount == 0) {
        return;
    }
    const auto firstRun = static_cast<std::size_t>(code.firstRun);
    const auto start = static_cast<std::size_t>(preview_.runs_[firstRun].textStart);
    const PreviewRun& last = preview_.runs_.back();
    const std::size_t size = static_cast<std::size_t>(last.textStart + last.textLength) - start;
    if (size == 0 || size > kLongestHighlighted) {
        return;
    }
    MarkdownPreview::CodeKey key{*grammar, preview_.text_.substr(start, size)};
    std::shared_ptr<const std::vector<StyleId>> styles;
    for (const MarkdownPreview* const known : {earlier_, static_cast<const MarkdownPreview*>(&preview_)}) {
        if (known != nullptr && !styles) {
            const auto found = known->code_.find(key);
            styles = found == known->code_.end() ? nullptr : found->second;
        }
    }
    if (!styles) {
        const Rope text = Rope::fromText(key.second);
        SyntaxTree tree(*grammar);
        while (!tree.update(text, std::nullopt)) {
        }
        styles =
            std::make_shared<const std::vector<StyleId>>(tree.styles(text, {.start = {0}, .end = text.endOffset()}));
    }
    std::vector<PreviewRun> runs;
    for (std::size_t run = firstRun; run < preview_.runs_.size(); ++run) {
        PreviewRun rest = preview_.runs_[run];
        while (rest.textLength > 0) {
            const auto from = static_cast<std::size_t>(rest.textStart) - start;
            std::size_t end = from + 1;
            const std::size_t most = from + static_cast<std::size_t>(rest.textLength);
            while (end < most && (*styles)[end] == (*styles)[from]) {
                ++end;
            }
            PreviewRun piece = rest;
            const auto length = static_cast<std::int64_t>(end - from);
            piece.code = (*styles)[from];
            piece.textLength = length;
            rest.textStart += length;
            rest.textLength -= length;
            if (rest.isVerbatim) {
                piece.source.end = piece.source.start + length;
                rest.source.start = piece.source.end;
            }
            runs.push_back(piece);
        }
    }
    preview_.code_.try_emplace(std::move(key), std::move(styles));
    preview_.runs_.resize(firstRun);
    preview_.runs_.insert(preview_.runs_.end(), runs.begin(), runs.end());
    code.runCount = static_cast<std::int32_t>(runs.size());
}

// MARK: Telling what changed

namespace {

class Fingerprint {
public:
    void add(std::uint64_t value) {
        constexpr std::uint64_t kPrime = 0x100000001B3;
        hash_ = (hash_ ^ value) * kPrime;
        hash_ ^= hash_ >> 29U;
    }
    void add(std::string_view text) {
        add(static_cast<std::uint64_t>(text.size()));
        for (const char character : text) {
            add(static_cast<std::uint64_t>(static_cast<unsigned char>(character)));
        }
    }
    void add(const PreviewLength& length) {
        add(static_cast<std::uint64_t>(length.value * 1000));
        add(static_cast<std::uint64_t>(length.isPercent));
    }
    [[nodiscard]] std::uint64_t value() const { return hash_; }

private:
    std::uint64_t hash_ = 0xCBF29CE484222325;
};

} // namespace

std::uint64_t PreviewBuilder::fingerprint(const PreviewBlock& first, std::int32_t start) const {
    Fingerprint print;
    const auto addNumbers = [&](std::initializer_list<std::int64_t> values) {
        for (const std::int64_t value : values) {
            print.add(static_cast<std::uint64_t>(value));
        }
    };
    const auto addSource = [&](ByteRange source) {
        addNumbers({source.start - first.source.start, source.end - first.source.start});
    };
    for (std::int32_t index = start; index < first.end; ++index) {
        const PreviewBlock& block = preview_.blocks_[static_cast<std::size_t>(index)];
        addNumbers({static_cast<int>(block.kind), block.end - start, block.runCount, static_cast<int>(block.alignment),
                    block.hasSpacing, block.level, static_cast<int>(block.alert), block.number, block.isNumbered,
                    static_cast<int>(block.task), block.rows, block.columns, block.row, block.column, block.isHeader,
                    block.isOpen, static_cast<int>(block.hidden), block.hiddenCount, block.isChosen});
        addSource(block.source);
        if (block.task != PreviewTask::None) {
            addSource(block.taskSource);
        }
        if (block.markLength > 0) {
            addSource(block.mark);
            addSource({.start = block.textStart, .end = block.textStart});
            print.add(
                std::string_view(preview_.text_)
                    .substr(static_cast<std::size_t>(block.markStart), static_cast<std::size_t>(block.markLength)));
        }
        const bool isLeaf = block.runCount > 0;
        for (std::int32_t number = block.firstRun; isLeaf && number < block.firstRun + block.runCount; ++number) {
            const PreviewRun& run = preview_.runs_[static_cast<std::size_t>(number)];
            addNumbers({static_cast<int>(run.kind), run.styles, static_cast<int>(run.code), run.isVerbatim});
            addSource(run.source);
            if (run.kind == PreviewRunKind::Mark || run.kind == PreviewRunKind::Fence) {
                addSource(run.span);
            }
            print.add(std::string_view(preview_.text_)
                          .substr(static_cast<std::size_t>(run.textStart), static_cast<std::size_t>(run.textLength)));
            if (run.link >= 0) {
                const PreviewLink& link = preview_.links_[static_cast<std::size_t>(run.link)];
                print.add(link.address);
                print.add(link.title);
            }
            if (run.image >= 0) {
                const PreviewImage& image = preview_.images_[static_cast<std::size_t>(run.image)];
                for (const std::string& text : {image.address, image.darkAddress, image.description, image.title}) {
                    print.add(text);
                }
                print.add(image.width);
                print.add(image.height);
            }
        }
    }
    return print.value();
}

void PreviewBuilder::addParts() {
    const auto count = static_cast<std::int32_t>(preview_.blocks_.size());
    bool isFootnote = false;
    for (std::int32_t index = 0; index < count;) {
        const PreviewBlock& first = block(index);
        if (isForEditing_ && first.kind == PreviewBlockKind::Footnotes) {
            isFootnote = true;
            ++index;
            continue;
        }
        // The first footnote has a line above it.
        const bool isFirst = isFootnote && (preview_.parts_.empty() || !preview_.parts_.back().isFootnote);
        preview_.parts_.push_back({.block = index,
                                   .source = first.source,
                                   .fingerprint = fingerprint(first, index) + (isFirst ? 1 : 0),
                                   .isFootnote = isFootnote});
        index = first.end;
    }
}

} // namespace transom
