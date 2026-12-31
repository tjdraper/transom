#pragma once

#include "Elements.h"
#include "TransomCore/MarkdownPreview.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace transom {

// Lays a file's elements out as blocks and the runs of text in them, with spaces and line breaks as a browser has
// them.
class PreviewBuilder {
public:
    // With one reference to it, which is the caller's.
    static MarkdownPreview* make(std::vector<markdown::Element> elements, const MarkdownPreview* earlier);

private:
    PreviewBuilder(std::vector<markdown::Element> elements, const MarkdownPreview* earlier, MarkdownPreview& preview)
        : elements_(std::move(elements)), earlier_(earlier), preview_(preview) {}

    void build();

    // What an element passes on to all that's inside it.
    struct Context {
        std::uint16_t styles = 0;
        std::int32_t link = -1;
        PreviewAlignment alignment = PreviewAlignment::None;
        int headingLevel = 0;
        bool hasSpacing = false;
        bool isCode = false;
        bool keepsSpaces = false;
    };
    using Element = markdown::Element;

    [[nodiscard]] const Element& element(std::int32_t index) const {
        return elements_[static_cast<std::size_t>(index)];
    }
    [[nodiscard]] PreviewBlock& block(std::int32_t index) { return preview_.blocks_[static_cast<std::size_t>(index)]; }

    void addInside(const Element& parent, const Context& context);
    void add(const Element& element, Context context);
    void addText(const Element& element, const Context& context);
    void addImage(const Element& element, const Context& context, const PreviewImage& image);
    void addPicture(const Element& element, const Context& context);
    void addBlock(PreviewBlockKind kind, const Element& element, const Context& context);
    void addList(const Element& list, const Context& context);
    void addTable(const Element& table, const Context& context);
    void addCode(const Element& element, const Context& context);
    void addCodeText(const Element& element, const Context& context);
    void cutLastNewline(std::int32_t index);
    void addFrontMatter(const Element& element);

    std::int32_t openBlock(PreviewBlockKind kind, ByteRange source, const Context& context);
    void closeBlock(std::int32_t index);
    void needLeaf(ByteRange source, const Context& context);
    void closeLeaf();
    void addEmptyLeaf(ByteOffset place, const Context& context);
    void addRun(PreviewRunKind kind, std::string_view text, ByteRange source, bool isVerbatim, const Context& context);
    void flushSpace();

    void takeNames(const Element& element);
    void placeNames(std::int32_t index);
    void nameHeading(std::int32_t index);
    void highlight(std::int32_t index, const std::string& language);
    void addParts();
    [[nodiscard]] std::uint64_t fingerprint(const PreviewBlock& first, std::int32_t start) const;

    std::vector<Element> elements_;
    const MarkdownPreview* earlier_;
    MarkdownPreview& preview_;
    // The block that text goes in, or -1.
    std::int32_t leaf_ = -1;
    bool hasText_ = false;
    // A space that only shows if there's text after it.
    struct Space {
        bool isPending = false;
        ByteRange source;
        bool isVerbatim = false;
        Context context;
    };
    Space space_;
    bool isAtPreStart_ = false;
    std::vector<std::string> waitingNames_;
    // How many headings have each name so far.
    std::map<std::string, int, std::less<>> headingNames_;
};

} // namespace transom
