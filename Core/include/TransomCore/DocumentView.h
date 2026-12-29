#pragma once

#include "TransomCore/Document.h"
#include "TransomCore/LineTable.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/RowLayout.h"
#include "TransomCore/Styles.h"

#include <atomic>
#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

// Swift only finds these outside a namespace.
void transomRetainDocumentView(transom::DocumentView* view);
void transomReleaseDocumentView(transom::DocumentView* view);

namespace transom {

enum class Motion : std::uint8_t {
    Left,
    Right,
    WordLeft,
    WordRight,
    Up,
    Down,
    RowStart,
    RowEnd,
    DocumentStart,
    DocumentEnd,
};

struct SelectionSpan {
    ByteOffset anchor;
    ByteOffset head;
};

// A piece of a line for a view to shape and draw. Its pointers are valid until the view's
// next layout.
struct Fragment {
    LineIndex line;
    ByteOffset start;
    ByteOffset end;
    std::int64_t row = 0;
    double x = 0;
    const char16_t* text = nullptr;
    std::int32_t textLength = 0;
    // In UTF-16 units, in order and never overlapping. What's between them is plain.
    const StyleSpan* styles = nullptr;
    std::int32_t styleCount = 0;
    // The same for two fragments that draw the same, so a view can reuse what it drew.
    std::uint64_t key = 0;
    bool startsLine = false;
    bool endsLine = false;
};

struct RowPosition {
    std::int64_t row = 0;
    double x = 0;
};

// One editor's view of a document: its cursors, what it scrolled to, and its layout. What's edited in
// one shows in them all.
class TRANSOM_SHARED_REFERENCE(transomRetainDocumentView, transomReleaseDocumentView) DocumentView {
public:
    // Keeps the document for as long as it's there itself.
    static DocumentView* create(Document* document) TRANSOM_RETURNS_RETAINED;
    DocumentView(const DocumentView&) = delete;
    DocumentView& operator=(const DocumentView&) = delete;
    DocumentView(DocumentView&&) = delete;
    DocumentView& operator=(DocumentView&&) = delete;

    // Layout. Rows count from the top of the document, and one row is one line of text on screen.
    void setLayoutMetrics(const LayoutMetrics& metrics);
    [[nodiscard]] std::int64_t rowCount() const { return lines_.rowCount(); }
    [[nodiscard]] double contentWidth() const;
    // Where the last top row is now, after edits or a new width moved it.
    [[nodiscard]] double anchoredTopRow() const;
    // The line at the top, and how many rows into it the view starts.
    [[nodiscard]] LineIndex topLine() const { return anchor_.line; }
    [[nodiscard]] double rowInTopLine() const { return anchor_.row; }
    void scrollTo(LineIndex line, double row);
    // Lays out the rows on screen, and returns the top row, corrected for lines above it whose
    // number of rows had only been estimated.
    double layoutViewport(double topRow, double rowsShown, double left, double right);
    [[nodiscard]] std::int32_t fragmentCount() const { return static_cast<std::int32_t>(fragments_.size()); }
    [[nodiscard]] Fragment fragment(std::int32_t index) const TRANSOM_INDEPENDENT_VALUE;
    [[nodiscard]] ByteOffset offsetInFragment(std::int32_t index, std::int32_t utf16Units) const;
    [[nodiscard]] std::int32_t utf16InFragment(std::int32_t index, ByteOffset offset) const;
    RowPosition position(ByteOffset offset);
    ByteOffset offsetAt(std::int64_t row, double x);

    // Selections, in order through the text and never overlapping.
    [[nodiscard]] std::int32_t selectionCount() const { return static_cast<std::int32_t>(selections_.size()); }
    [[nodiscard]] SelectionSpan selection(std::int32_t index) const;
    [[nodiscard]] SelectionSpan primarySelection() const { return selection(primary_); }
    void setSelection(ByteOffset anchor, ByteOffset head);
    void addCursor(ByteOffset offset);
    void addCursorOnNextRow(bool isAbove);
    void keepOnlyPrimary();
    void selectWord(ByteOffset offset);
    void selectLine(ByteOffset offset);
    void selectAll();
    void move(Motion motion, bool isExtending);
    void moveByRows(std::int64_t rows, bool isExtending);
    [[nodiscard]] std::string selectedText() const;

    // Editing, at every cursor.
    void insertText(const std::string& text);
    // Types text from elsewhere with the file's own line endings.
    void paste(const std::string& text);
    void insertNewline();
    void insertIndent();
    void replace(ByteRange range, const std::string& text);
    void removeInDirection(Motion motion);
    // The document's last step, whichever view it was made in.
    void undo() { document_->undo(*this); }
    void redo() { document_->redo(*this); }

    // Text an input method is still composing here. It isn't an undo step until it's committed.
    void setMarkedText(const std::string& text, std::int64_t selectedStart, std::int64_t selectedEnd);
    void commitMarkedText();
    void cancelMarkedText();
    [[nodiscard]] bool hasMarkedText() const { return marked_.has_value(); }
    [[nodiscard]] ByteRange markedRange() const { return marked_ ? marked_->range : ByteRange{}; }

private:
    friend class Document;
    friend void ::transomRetainDocumentView(DocumentView* view);
    friend void ::transomReleaseDocumentView(DocumentView* view);

    struct FragmentStorage {
        Fragment info;
        std::u16string text;
        std::vector<StyleSpan> styles;
        // The byte within the fragment that each UTF-16 unit starts at, when they differ.
        std::vector<std::int32_t> byteAtUnit;
    };
    struct LongLine {
        LineIndex line;
        std::vector<PieceStart> pieces;
        bool hasTabs = false;
    };
    struct Marked {
        ByteRange range;
        Rope replaced;
        std::vector<Selection> selectionsBefore;
    };
    struct ScrollAnchor {
        LineIndex line;
        double row = 0;
    };
    struct Place {
        LineIndex line;
        std::int64_t byte = 0;
    };

    explicit DocumentView(Document* document);
    ~DocumentView();

    [[nodiscard]] const Rope& rope() const { return document_->text(); }
    [[nodiscard]] ByteRange lineRange(LineIndex line) const { return document_->lineRange(line); }

    // What the document tells it of a change. Selections can be left between a character's bytes, or
    // out of order, until `settleSelections`.
    void readLines();
    void startOver();
    void linesChanged(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines,
                      const LineEdit& edit);
    void moveSelections(ByteRange removed, std::int64_t inserted);
    void settleSelections();
    void takeSelections(const std::vector<Selection>& selections);
    [[nodiscard]] std::vector<std::pair<Place, Place>> places() const;
    void takePlaces(const std::vector<std::pair<Place, Place>>& places);

    void updateLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines);
    void updateLongLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines,
                         const LineEdit& edit);
    [[nodiscard]] std::uint32_t estimatedRows(std::uint32_t length) const;
    std::vector<PieceStart> piecesOf(LineIndex line);
    bool makeExact(LineIndex line);
    void rebuildFragments(double topRow, double rowsShown, double left, double right);
    void addFragment(LineIndex line, ByteRange bytes, std::int64_t row, double x, ByteOffset lineStart);

    void applyTransaction(const std::vector<std::pair<ByteRange, Rope>>& replacements, Document::EditKind kind);
    void normalizeSelections();
    [[nodiscard]] ByteOffset moved(const Selection& selection, Motion motion);

    std::atomic<int> references_{1};
    Document* document_;

    LineTable lines_;
    LayoutMetrics metrics_;
    std::vector<LongLine> longLines_;
    std::vector<FragmentStorage> fragments_;
    ScrollAnchor anchor_;

    std::vector<Selection> selections_{Selection{}};
    std::int32_t primary_ = 0;
    bool isUnsettled_ = false;
    std::optional<Marked> marked_;
};

} // namespace transom
