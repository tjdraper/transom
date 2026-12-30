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
#include <span>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

// Swift only finds these outside a namespace.
void transomRetainDocumentView(transom::DocumentView* view);
void transomReleaseDocumentView(transom::DocumentView* view);

namespace transom {

class Surroundings;
struct SurroundingLine;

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

struct BracketPair {
    bool isFound = false;
    // Each is one byte long. The first is the one by the cursor.
    ByteOffset first;
    ByteOffset second;
};

struct SelectionSpan {
    ByteOffset anchor;
    ByteOffset head;
};

// Swift can only make a list whose type has a name.
using SelectionSpans = std::vector<SelectionSpan>;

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
    // Whether more of the line comes after it, and hasn't arrived.
    bool isCut = false;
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
    [[nodiscard]] std::int64_t rowCount() const { return isWrapped() ? lines_.rowCount() : rope().lineCount(); }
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
    // Several at once, in any order. The last is the main one.
    void selectSpans(const SelectionSpans& spans);
    void addCursor(ByteOffset offset);
    // Going back the way it came takes away the last one instead.
    void addCursorOnNextRow(bool isAbove);
    // One at the end of each selected line.
    void addCursorsToLineEnds();
    // Selects the word at the cursor, and from then on the next place with the same text too, starting over
    // at the end. False when there's no other.
    bool addNextOccurrence();
    void removeLastOccurrence();
    void selectAllOccurrences();
    // Everything between two corners, with a selection in each row.
    void selectColumns(RowPosition from, RowPosition until);
    // Whether extending the selection makes it a rectangle.
    [[nodiscard]] bool selectsColumns() const { return selectsColumns_; }
    void setSelectsColumns(bool selectsColumns);
    void keepOnlyPrimary();
    void selectWord(ByteOffset offset);
    void selectLine(ByteOffset offset);
    void selectAll();
    void move(Motion motion, bool isExtending);
    void moveByRows(std::int64_t rows, bool isExtending);
    [[nodiscard]] std::string selectedText() const;
    // Whether some of what would be copied hasn't arrived.
    [[nodiscard]] bool isSelectionMissing() const;
    // The bracket by the cursor, and the one that belongs with it.
    [[nodiscard]] BracketPair bracketsAtCursor() const;
    void moveToMatchingBracket(bool isExtending);

    // Editing, at every cursor.
    void insertText(const std::string& text);
    // One character from the keyboard, with what that brings along, such as a closing bracket.
    void typeText(const std::string& text);
    // Text in place of some that's by the main cursor, and of the same by the others, as for an accent.
    void replaceTyped(ByteRange range, const std::string& text);
    void replace(ByteRange range, const std::string& text);
    void removeInDirection(Motion motion);
    // What Delete does: also a pair of brackets, or the indentation.
    void removeBackward();
    void insertNewline();
    // Leaves the cursor where it is.
    void splitLine();
    void startNewLine(bool isAbove);
    // Also a new indentation for selected lines.
    void insertIndent();

    // The selected text, or the cursors' lines when nothing is selected.
    [[nodiscard]] bool copiesWholeLines() const;
    [[nodiscard]] std::string copiedText() const;
    void cut();
    // Text from elsewhere, with the file's own line endings. Whole lines go above the cursor's.
    void paste(const std::string& text, bool isWholeLines);
    void pasteAsIs(const std::string& text);

    // Whole lines, those with a cursor or a selection.
    void duplicate();
    void removeLines();
    void moveLines(bool isUp);
    void joinLines();
    void indentLines();
    void outdentLines();
    void autoIndentLines();
    void toggleLineComment();
    void toggleBlockComment();
    void toggleCase();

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
        // False while only its beginning is laid out, which is all that's needed until someone scrolls
        // to the right.
        bool isWhole = false;
    };
    struct Marked {
        ByteRange range;
        Rope replaced;
        std::vector<Selection> selectionsBefore;
        std::int32_t primaryBefore = 0;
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
    // What's here of a line.
    [[nodiscard]] ArrivedLine arrivedLine(LineIndex line) const { return rope().arrivedLine(line); }
    [[nodiscard]] bool isWrapped() const { return metrics_.wrapWidth > 0; }

    // What the document tells it of a change. Selections can be left between a character's bytes, or
    // out of order, until `settleSelections`.
    void readLines();
    void startOver();
    // More of the text is here, from one place to another.
    void textArrived(ByteRange range);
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
    [[nodiscard]] std::int64_t estimatedRows(std::int64_t length) const;
    [[nodiscard]] std::int64_t firstRow(LineIndex line) const;
    [[nodiscard]] LineTable::Location locate(std::int64_t row) const;
    // Until one that starts past `until`, when the line isn't wrapped. They're valid until the next call.
    std::span<const PieceStart> piecesOf(LineIndex line, const PieceStart& until);
    bool makeExact(LineIndex line);
    void rebuildFragments(double topRow, double rowsShown, double left, double right);
    void addFragment(LineIndex line, ByteRange bytes, std::int64_t row, double x, ByteOffset lineStart);

    struct Edit {
        ByteRange range;
        Rope text;
    };
    struct LineBlock {
        LineIndex first;
        LineIndex last;
    };
    struct Typed;
    struct Occurrences {
        std::string text;
        bool isWholeWords = false;
        // In the order they were added.
        std::vector<Selection> added;
        std::vector<Selection> all;
    };
    struct RowCursors {
        std::vector<Selection> before;
        std::vector<Selection> after;
        bool isAbove = false;
    };

    // The edits are in order, and count in the text before any is made. The selections are in the text after.
    void applyEdits(const std::vector<Edit>& edits, std::vector<Selection> selections, Document::EditKind kind);
    // The same, with the selections staying on their text.
    void applyEdits(const std::vector<Edit>& edits, Document::EditKind kind);
    void applyTyped(const std::vector<Typed>& typed, Document::EditKind kind);
    void insertAs(const Rope& text, Document::EditKind kind);
    void removeRanges(const std::vector<Edit>& edits);
    [[nodiscard]] static ByteOffset moved(const std::vector<Edit>& edits, ByteOffset offset, bool isAfterInserted);
    [[nodiscard]] Rope newline() const {
        return Rope::fromText(std::string(Document::lineBreak(document_->lineEnding())));
    }

    [[nodiscard]] Typed typedAt(Surroundings& around, const Selection& selection, const std::string& text) const;
    [[nodiscard]] Typed typedQuoteAt(Surroundings& around, ByteOffset offset, char quote) const;
    [[nodiscard]] Typed typedTagEndAt(Surroundings& around, ByteOffset offset, char character) const;
    void indentMember(Surroundings& around, const SurroundingLine& line, std::vector<Edit>& edits) const;
    [[nodiscard]] Typed newlineInMarkdown(ByteRange range, std::string_view before, const std::string& ending) const;
    [[nodiscard]] Typed newlineAt(Surroundings& around, const Selection& selection) const;
    [[nodiscard]] Typed removedBackwardAt(Surroundings& around, const Selection& selection) const;
    void indentTypedLines(Document::EditKind kind);
    [[nodiscard]] bool isCommentClosed(ByteOffset offset) const;

    // The lines of each selection, with those that share or touch lines as one.
    [[nodiscard]] std::vector<LineBlock> lineBlocks() const;
    [[nodiscard]] LineBlock linesOf(const Selection& selection) const;
    [[nodiscard]] double xInLine(ByteOffset offset) const;
    [[nodiscard]] ByteOffset offsetInLine(LineIndex line, double x) const;
    void changeIndentation(int steps);
    void pasteLines(const std::string& text);
    [[nodiscard]] std::string atLevelOf(const std::string& lines, LineIndex index) const;
    [[nodiscard]] std::string indentedForPasting(const std::string& text, const Selection& selection) const;
    [[nodiscard]] std::optional<Selection> nextOccurrence(ByteOffset from, ByteOffset until) const;
    void startOccurrences();
    [[nodiscard]] ByteRange wordAt(ByteOffset offset) const;
    void extendColumns(Motion motion, std::int64_t rows);
    void applyIndents(const std::vector<Edit>& edits, Document::EditKind kind);
    [[nodiscard]] std::optional<ByteRange> blockCommentAt(ByteRange range, const std::string& open,
                                                          const std::string& close) const;
    void normalizeSelections();
    [[nodiscard]] ByteOffset moved(const Selection& selection, Motion motion);

    std::atomic<int> references_{1};
    Document* document_;

    // Only for wrapped lines. Otherwise each is a row, and the text says the rest.
    LineTable lines_;
    LayoutMetrics metrics_;
    std::vector<LongLine> longLines_;
    std::vector<PieceStart> shortLine_;
    std::vector<FragmentStorage> fragments_;
    ScrollAnchor anchor_;

    std::vector<Selection> selections_{Selection{}};
    std::int32_t primary_ = 0;
    Occurrences occurrences_;
    std::vector<RowCursors> rowCursors_;
    bool selectsColumns_ = false;
    // The corners of a rectangle that's being selected, and the selections it made.
    RowPosition columnsFrom_;
    RowPosition columnsUntil_;
    std::vector<Selection> columnSelections_;
    bool isUnsettled_ = false;
    std::optional<Marked> marked_;
};

} // namespace transom
