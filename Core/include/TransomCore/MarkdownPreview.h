#pragma once

#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/Styles.h"
#include "TransomCore/SwiftBridging.h"

#include <atomic>
#include <cstdint>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace transom {
class MarkdownPreview;
} // namespace transom

// Swift only finds these outside a namespace.
void transomRetainMarkdownPreview(transom::MarkdownPreview* preview);
void transomReleaseMarkdownPreview(transom::MarkdownPreview* preview);

namespace transom {

enum class PreviewBlockKind : std::uint8_t {
    // Only holds other blocks.
    Group,
    Quote,
    Alert,
    List,
    Item,
    Description,
    Table,
    Row,
    Cell,
    Details,
    Summary,
    Footnotes,
    Footnote,
    // Only for editing: something that's edited as its code. It holds the blocks that it looks like, and its runs are
    // that code, which shows in place of them while the cursor is in it.
    Written,
    // These hold no blocks. All but the first have runs.
    Rule,
    Paragraph,
    Heading,
    Code,
    FrontMatter,
};

enum class PreviewAlert : std::uint8_t { None, Note, Tip, Important, Warning, Caution };
enum class PreviewAlignment : std::uint8_t { None, Left, Center, Right };
// What there's nothing to see of, apart from its code: `[name]: address` lines, a comment, a footnote that nothing
// refers to, or HTML without anything to show. `Several` is for more than one sort, right after each other.
enum class PreviewHidden : std::uint8_t { None, Links, Comment, Footnote, Html, Several };
enum class PreviewTask : std::uint8_t { None, Open, Done };

struct PreviewBlock {
    PreviewBlockKind kind = PreviewBlockKind::Group;
    // One past the last block inside it. The next one is right after it.
    std::int32_t end = 0;
    ByteRange source;
    std::int32_t firstRun = 0;
    std::int32_t runCount = 0;
    PreviewAlignment alignment = PreviewAlignment::None;
    // Whether there's room around a paragraph, which there isn't in a list whose items follow each other.
    bool hasSpacing = false;
    // Of a heading, from 1 to 6.
    std::int32_t level = 0;
    PreviewAlert alert = PreviewAlert::None;
    // Of an item or a footnote. An item without one has a bullet.
    std::int32_t number = 0;
    bool isNumbered = false;
    PreviewTask task = PreviewTask::None;
    // The task's box in the text.
    ByteRange taskSource;
    // How many a table has, and where a cell is and how much of the table it takes up.
    std::int32_t rows = 0;
    std::int32_t columns = 0;
    std::int32_t row = 0;
    std::int32_t column = 0;
    // For editing, the `-` or `1.` of an item, and the `>` that a quote's first line starts with, in the bytes of
    // `text` too. Empty for one that isn't written that way, as in HTML.
    ByteRange mark;
    std::int64_t markStart = 0;
    std::int64_t markLength = 0;
    // Where the text after it and after a task's box starts.
    ByteOffset textStart;
    bool isHeader = false;
    // Whether a `<details>` starts open.
    bool isOpen = false;
    // Of what's written, for one that holds no blocks, and how many there are.
    PreviewHidden hidden = PreviewHidden::None;
    std::int32_t hiddenCount = 0;
    // Whether it's only there since it was asked for.
    bool isChosen = false;
};

// These are only there for editing, apart from the first three, and only show while the cursor is in what they belong
// to: a mark, such as `**`, the fences of a block of code or of front matter, and what an image is written with. The
// last comes right after its image, and is from the same place in the file.
enum class PreviewRunKind : std::uint8_t { Text, Break, Image, Mark, Fence, ImageCode };

// What a run's `styles` are made of.
enum class PreviewStyle : std::uint16_t {
    Bold = 1,
    Italic = 2,
    Strikethrough = 4,
    Underline = 8,
    Mark = 16,
    Subscript = 32,
    Superscript = 64,
    Keyboard = 128,
    Code = 256,
    Small = 512,
};

struct PreviewRun {
    PreviewRunKind kind = PreviewRunKind::Text;
    std::uint16_t styles = 0;
    // In highlighted code.
    StyleId code = StyleId::Plain;
    // Whether its text is just as in the file, so that a place in one is a place in the other.
    bool isVerbatim = true;
    ByteRange source;
    // What a mark or a fence belongs to, both of its marks included.
    ByteRange span;
    // In the bytes of `text`.
    std::int64_t textStart = 0;
    std::int64_t textLength = 0;
    // -1 for none.
    std::int32_t link = -1;
    std::int32_t image = -1;
    [[nodiscard]] bool has(PreviewStyle style) const { return (styles & static_cast<std::uint16_t>(style)) != 0; }
};

struct PreviewLink {
    std::string address;
    std::string title;
};

struct PreviewLength {
    double value = 0;
    bool isPercent = false;
};

struct PreviewImage {
    std::string address;
    // For dark mode, when it has another one.
    std::string darkAddress;
    // What it shows, in words.
    std::string description;
    std::string title;
    // 0 for its own size.
    PreviewLength width;
    PreviewLength height;
};

// One of the blocks that aren't in any other. For editing, a footnote is one too, and those come last, in the order
// that they're referred to and not in the one they're written in. They can also be inside another part's source.
struct PreviewPart {
    std::int32_t block = 0;
    ByteRange source;
    // The same for two that look the same and have the same text in the same places, wherever each starts.
    std::uint64_t fingerprint = 0;
    bool isFootnote = false;
};

// What a Markdown file looks like: its blocks, each with the text inside it, and where each is from. HTML in it is
// read as a browser would, and becomes the same kinds of blocks. Nothing in it runs or is loaded.
//
// It never changes once it's made, so any thread can use it.
class TRANSOM_SHARED_REFERENCE(transomRetainMarkdownPreview, transomReleaseMarkdownPreview) MarkdownPreview {
public:
    MarkdownPreview(const MarkdownPreview&) = delete;
    MarkdownPreview& operator=(const MarkdownPreview&) = delete;
    MarkdownPreview(MarkdownPreview&&) = delete;
    MarkdownPreview& operator=(MarkdownPreview&&) = delete;

    static MarkdownPreview* read(const Rope& text) TRANSOM_RETURNS_RETAINED;
    // The same, without highlighting any code again that was in an earlier one.
    static MarkdownPreview* readAfter(const MarkdownPreview* earlier, const Rope& text) TRANSOM_RETURNS_RETAINED;
    // For editing in the preview, where the cursor has to have a place for all that can be typed. The runs of a
    // paragraph or a heading leave out nothing of its text, marks and spaces included, and those of a block of code
    // have its fences. A cell's have the spaces at its end only as far as the cursor. Empty lines that aren't
    // only between two blocks are paragraphs. So is one with the cursor, which is read as if something was typed there.
    //
    // A whole block of HTML is a `Written` block, with any Markdown inside it, and so is what doesn't show at all. So
    // is the block with the cursor, when `isBlockAsCode`. Each footnote is a part, in the place it has on screen.
    static MarkdownPreview* readForEditing(const MarkdownPreview* earlier, const Rope& text, ByteOffset cursor,
                                           bool isBlockAsCode) TRANSOM_RETURNS_RETAINED;
    // Whether the text is read another way because the cursor is there.
    [[nodiscard]] static bool isEmptyPlace(const Rope& text, ByteOffset cursor);
    // Whether a mark shows with a selection's ends at these places.
    [[nodiscard]] static bool showsMark(ByteRange span, ByteOffset anchor, ByteOffset head);

    // Each block comes before those inside it. The pointers are good for as long as this is.
    [[nodiscard]] std::int32_t blockCount() const { return static_cast<std::int32_t>(blocks_.size()); }
    [[nodiscard]] const PreviewBlock* blocks() const TRANSOM_INDEPENDENT_VALUE { return blocks_.data(); }
    [[nodiscard]] std::int32_t runCount() const { return static_cast<std::int32_t>(runs_.size()); }
    [[nodiscard]] const PreviewRun* runs() const TRANSOM_INDEPENDENT_VALUE { return runs_.data(); }
    [[nodiscard]] const char* text() const TRANSOM_INDEPENDENT_VALUE { return text_.data(); }
    [[nodiscard]] std::int64_t textSize() const { return static_cast<std::int64_t>(text_.size()); }

    [[nodiscard]] PreviewLink link(std::int32_t index) const { return links_[static_cast<std::size_t>(index)]; }
    [[nodiscard]] PreviewImage image(std::int32_t index) const { return images_[static_cast<std::size_t>(index)]; }

    [[nodiscard]] std::int32_t partCount() const { return static_cast<std::int32_t>(parts_.size()); }
    [[nodiscard]] PreviewPart part(std::int32_t index) const { return parts_[static_cast<std::size_t>(index)]; }

    // The block that a link such as `#installing` goes to, or -1.
    [[nodiscard]] std::int32_t blockNamed(const std::string& name) const;

private:
    friend class PreviewBuilder;
    friend void ::transomRetainMarkdownPreview(MarkdownPreview* preview);
    friend void ::transomReleaseMarkdownPreview(MarkdownPreview* preview);

    MarkdownPreview() = default;
    ~MarkdownPreview() = default;

    std::atomic<int> references_{1};
    std::vector<PreviewBlock> blocks_;
    std::vector<PreviewRun> runs_;
    std::string text_;
    std::vector<PreviewLink> links_;
    std::vector<PreviewImage> images_;
    std::vector<PreviewPart> parts_;
    std::map<std::string, std::int32_t, std::less<>> names_;
    // By its language's grammar and its text, a style for each byte.
    using CodeKey = std::pair<std::int32_t, std::string>;
    std::map<CodeKey, std::shared_ptr<const std::vector<StyleId>>> code_;
};

} // namespace transom
