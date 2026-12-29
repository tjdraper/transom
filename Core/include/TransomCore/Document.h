#pragma once

#include "TransomCore/LineTable.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/RowLayout.h"

#include <atomic>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#if __has_include(<swift/bridging>)
#include <swift/bridging>
#define TRANSOM_SHARED_REFERENCE(retain, release) SWIFT_SHARED_REFERENCE(retain, release)
#define TRANSOM_RETURNS_RETAINED SWIFT_RETURNS_RETAINED
#define TRANSOM_INDEPENDENT_VALUE SWIFT_RETURNS_INDEPENDENT_VALUE
#else
#define TRANSOM_SHARED_REFERENCE(retain, release)
#define TRANSOM_RETURNS_RETAINED
#define TRANSOM_INDEPENDENT_VALUE
#endif

namespace transom {
class Document;
}

// Swift only finds these outside a namespace.
void transomRetainDocument(transom::Document* document);
void transomReleaseDocument(transom::Document* document);

namespace transom {

enum class LineEnding : std::uint8_t { Lf, CrLf };

// What pressing Tab types, read from the file.
struct Indentation {
    bool usesTabs = false;
    int columns = 4;
};

// Replaces `range` of the text as it was just before.
struct TextChange {
    ByteRange range;
    std::string text;
};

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

struct Selection {
    ByteOffset anchor;
    ByteOffset head;
    // The x position that moving up and down returns to after a shorter row.
    std::optional<double> goalX;

    [[nodiscard]] ByteRange range() const { return {.start = std::min(anchor, head), .end = std::max(anchor, head)}; }
    friend bool operator==(const Selection& left, const Selection& right) {
        return left.anchor == right.anchor && left.head == right.head;
    }
};

struct SelectionSpan {
    ByteOffset anchor;
    ByteOffset head;
};

// A piece of a line for a view to shape and draw. Its pointers are valid until the document's
// next layout or change.
struct Fragment {
    LineIndex line;
    ByteOffset start;
    ByteOffset end;
    std::int64_t row = 0;
    double x = 0;
    const char16_t* text = nullptr;
    std::int32_t textLength = 0;
    // The same for two fragments that draw the same, so a view can reuse what it drew.
    std::uint64_t key = 0;
    bool startsLine = false;
    bool endsLine = false;
};

struct RowPosition {
    std::int64_t row = 0;
    double x = 0;
};

class TRANSOM_SHARED_REFERENCE(transomRetainDocument, transomReleaseDocument) Document {
public:
    static Document* create() TRANSOM_RETURNS_RETAINED;
    Document(const Document&) = delete;
    Document& operator=(const Document&) = delete;
    Document(Document&&) = delete;
    Document& operator=(Document&&) = delete;

    // Starts over, with nothing to undo.
    void setText(std::string text);
    // Adds the next part of a text that's still arriving.
    void append(const std::string& text);
    // Reads the line endings and indentation the text uses, once all of it is here.
    void readFormat();
    [[nodiscard]] std::string string() const { return text_.string(); }
    [[nodiscard]] const Rope& text() const { return text_; }

    // What was typed, undone, and redone since the list was last cleared, in the order it happened.
    [[nodiscard]] std::int32_t pendingChangeCount() const { return static_cast<std::int32_t>(pendingChanges_.size()); }
    [[nodiscard]] TextChange pendingChange(std::int32_t index) const;
    void clearPendingChanges() { pendingChanges_.clear(); }

    // Changes made by another program or device. All of them count in the text before any is made, in
    // order. Together they're one undo step, and aren't pending changes.
    void addArriving(ByteRange range, const std::string& text);
    void applyArriving();
    // The same, for a whole new text.
    void replaceFromElsewhere(const std::string& text);

    [[nodiscard]] LineEnding lineEnding() const { return lineEnding_; }
    void convertLineEndings(LineEnding ending);
    [[nodiscard]] Indentation indentation() const { return indentation_; }
    void setIndentation(Indentation indentation) { indentation_ = indentation; }

    // Layout. Rows count from the top of the document, and one row is one line of text on screen.
    void setLayoutMetrics(const LayoutMetrics& metrics);
    [[nodiscard]] std::int64_t rowCount() const { return lines_.rowCount(); }
    [[nodiscard]] double contentWidth() const;
    [[nodiscard]] std::int64_t lines() const { return lines_.lineCount(); }
    [[nodiscard]] LineIndex lineOf(ByteOffset offset) const { return text_.line(offset); }
    [[nodiscard]] ByteOffset startOf(LineIndex line) const { return text_.lineStart(line); }
    [[nodiscard]] ByteOffset endOf(LineIndex line) const { return text_.lineEnd(line); }
    // Before the line's ending, whichever kind it is.
    [[nodiscard]] ByteOffset visibleEnd(LineIndex line) const;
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
    [[nodiscard]] bool canUndo() const { return !undo_.empty(); }
    [[nodiscard]] bool canRedo() const { return !redo_.empty(); }
    void undo();
    void redo();

    // Text an input method is still composing. It isn't an undo step until it's committed.
    void setMarkedText(const std::string& text, std::int64_t selectedStart, std::int64_t selectedEnd);
    void commitMarkedText();
    void cancelMarkedText();
    [[nodiscard]] bool hasMarkedText() const { return marked_.has_value(); }
    [[nodiscard]] ByteRange markedRange() const { return marked_ ? marked_->range : ByteRange{}; }

    [[nodiscard]] Utf16Offset utf16(ByteOffset offset) const { return text_.utf16(offset); }
    [[nodiscard]] ByteOffset byte(Utf16Offset offset) const { return text_.byte(offset); }
    [[nodiscard]] std::int64_t utf16Count() const { return text_.metrics().utf16Units; }
    [[nodiscard]] std::u16string utf16Text(Utf16Range range) const;

private:
    friend void ::transomRetainDocument(Document* document);
    friend void ::transomReleaseDocument(Document* document);

    static constexpr int kDefaultColumns = 4;

    struct LoggedChange {
        ByteRange range;
        Rope text;
    };
    struct Change {
        ByteOffset start;
        Rope removed;
        Rope inserted;
    };
    enum class EditKind : std::uint8_t { Typing, Deleting, Other };
    struct Transaction {
        std::vector<Change> changes;
        std::vector<Selection> selectionsBefore;
        std::vector<Selection> selectionsAfter;
        EditKind kind = EditKind::Other;
    };
    struct FragmentStorage {
        Fragment info;
        std::u16string text;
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

    Document() = default;
    ~Document() = default;

    void applyChange(ByteRange removed, const Rope& inserted);
    // Also remembers it as a pending change.
    void edit(ByteRange removed, const Rope& inserted);
    [[nodiscard]] bool isInsideCharacter(ByteOffset offset) const;
    void applyTransaction(const std::vector<std::pair<ByteRange, Rope>>& replacements, EditKind kind);
    void record(Transaction transaction);
    void updateLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines);
    void updateLongLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines,
                         const LineEdit& edit);

    [[nodiscard]] ByteRange lineRange(LineIndex line) const { return {text_.lineStart(line), text_.lineEnd(line)}; }
    [[nodiscard]] std::uint32_t estimatedRows(std::uint32_t length) const;
    std::vector<PieceStart> piecesOf(LineIndex line);
    bool makeExact(LineIndex line);
    void rebuildFragments(double topRow, double rowsShown, double left, double right);
    void addFragment(LineIndex line, ByteRange bytes, std::int64_t row, double x, ByteOffset lineStart);

    void normalizeSelections();
    [[nodiscard]] ByteOffset moved(const Selection& selection, Motion motion);

    std::atomic<int> references_{1};
    Rope text_;
    LineEnding lineEnding_ = LineEnding::Lf;
    Indentation indentation_;
    std::vector<LoggedChange> pendingChanges_;
    std::vector<LoggedChange> arriving_;

    LineTable lines_;
    LayoutMetrics metrics_;
    std::vector<LongLine> longLines_;
    std::vector<FragmentStorage> fragments_;
    ScrollAnchor anchor_;

    std::vector<Selection> selections_{Selection{}};
    std::int32_t primary_ = 0;
    std::vector<Transaction> undo_;
    std::vector<Transaction> redo_;
    std::optional<Marked> marked_;
};

} // namespace transom
