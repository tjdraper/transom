#pragma once

#include "TransomCore/Comparing.h"
#include "TransomCore/Document.h"
#include "TransomCore/FoldedLines.h"
#include "TransomCore/LineTable.h"
#include "TransomCore/MarkdownFormat.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/RowLayout.h"
#include "TransomCore/Search.h"
#include "TransomCore/Styles.h"

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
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

class MarkdownBlocks;
class MarkdownCode;
class MarkdownTables;
class MarkdownWritten;
class MatchList;
class Surroundings;
struct FormattedMarkdown;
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

enum class SearchStep : std::uint8_t { NoneFound, Found, StartedOver };

struct BracketPair {
    bool isFound = false;
    // Each is one byte long. The first is the one by the cursor.
    ByteOffset first;
    ByteOffset second;
};

// What the cursor is in on screen, in a Markdown file's preview. It saves reading the file again for each letter.
// `Written` is what's edited as its code, such as HTML, and a file's settings.
enum class PreviewPlace : std::uint8_t { Text, Code, Cell, Written };
using PreviewPlaces = std::vector<PreviewPlace>;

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
    // Whether the lines below this one are folded into it, and whether some could be.
    bool isFolded = false;
    bool canFold = false;
    // How many levels of indentation to draw a line for. A blank line has those of the code around it.
    std::int32_t guides = 0;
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
    // A text with a line of tens of megabytes isn't wrapped, whatever is asked for.
    void setLayoutMetrics(const LayoutMetrics& requested);
    [[nodiscard]] bool isWrapped() const { return metrics_.wrapWidth > 0; }
    [[nodiscard]] std::int64_t rowCount() const;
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
    // Makes curly quotes of the straight ones that were just typed in a Markdown file, apart from those in code, tags,
    // and addresses. It's an undo step of its own, so undoing once brings the straight ones back.
    void curlTypedQuotes();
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
    // In a Markdown file's preview, and only at the main cursor. None of these breaks a table or a block of code: what
    // would is written another way, or it's false and nothing changes.
    //
    // Return: a new paragraph, the list's next item, or a new line of code. In a table, the cell below, or a line below
    // the table when that's the last thing in the file.
    bool insertParagraph(PreviewPlace place);
    // ⇧Return: a new line in the same paragraph or cell.
    bool insertLineBreak(PreviewPlace place);
    // Text that's typed or pasted. A task turns into a box as soon as its brackets are there, so a space or an `x`
    // after `- [` makes all of it, and going on to type the rest of it changes nothing. The first fence of a block of
    // code brings the last.
    bool typeInPreview(const std::string& text, PreviewPlace place);
    // Removes what's selected, or what Backspace does in code and in a cell.
    bool removeInPreview(PreviewPlace place);
    // Removes what's between a block and the one above, to join the two. When they can't be joined, the cursor goes to
    // the end of the one above.
    void joinInPreview(ByteRange between);
    // Tab and ⇧Tab in a table. After its last cell comes a new row.
    bool goToCell(bool isBackward);
    // The same in a block of code, or in what's edited as its code.
    bool indentCode(bool isOut, PreviewPlace place);
    // Goes to the empty line below a block of code that's the last thing in the file, when there is one.
    bool goBelowCode();
    // The items of a list with a selection, moved into the item before them or out of the one they're in. False when
    // there's nowhere to move them to.
    bool indentItems();
    bool outdentItems();
    // Takes off the innermost mark in front of a line's text: a task's box, an item's marker, or a quote's `>`. False
    // when there is none.
    bool removeBlockMark(ByteOffset textStart);
    // What Backspace does at the start of a footnote's text: one that's empty goes, and the cursor goes to the end
    // of what's above. False when there's text in it.
    bool removeEmptyFootnote(ByteOffset textStart);
    // Checks a task's box, or clears it. False when there's no box there.
    bool toggleTask(ByteOffset box);

    // `typeInPreview` at every cursor, each with what it's in. Where it would break a table or a block of code, nothing
    // changes, and it's false when that's so everywhere. As many lines as there are cursors go one to each.
    bool typeAtEachCursor(const std::string& text, const PreviewPlaces& places);
    // For any other key, when there are several cursors. Between the first and the last of these, `goToCursor` leaves
    // only one of them, and then the key does what it does there. The last cursor goes first, so that places in the
    // file that were found for the others before still hold. All of it is one undo step.
    void startEachCursor();
    void goToCursor(std::int32_t index);
    void finishEachCursor();

    // Does one of the Format menu's commands to the selections of a Markdown file, or undoes it when all of what's
    // selected has it already. False when there's nothing there that it can be done to, and then nothing changes.
    bool formatMarkdown(MarkdownFormat format);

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

    // Folding. A line can be folded once the text has been parsed.
    [[nodiscard]] bool isFolded(LineIndex line) const { return folded_.isFolded(line); }
    // Folds what starts on a line, or opens it. With everything inside it too, when asked.
    void toggleFold(LineIndex line, bool isWithNested);
    void foldAtCursors(bool isWithNested);
    void unfoldAtCursors(bool isWithNested);
    void foldAll();
    void unfoldAll();
    // Opens what hides a place. Returns whether anything did.
    bool unfoldAround(ByteOffset offset);
    [[nodiscard]] bool hasFolds() const { return !folded_.folds().empty(); }
    // The lines that others are folded into, for folding them again with `restoreFold`, which waits until
    // the text has been parsed.
    [[nodiscard]] std::vector<LineIndex> foldedLines() const;
    void restoreFold(LineIndex line) { foldsToRestore_.push_back(line); }

    // Finding text. What's found is kept as the text changes. When that takes reading all of it, there's a job to
    // run on another thread and hand back, and until then the matches there were stay with their text.
    void search(const SearchQuery& query);
    // What's wrong with a regular expression, or nothing.
    [[nodiscard]] std::string searchProblem() const;
    // Finds only what's inside the text that's selected now, or in all of it again.
    void searchInSelections(bool isLimited);
    [[nodiscard]] bool searchesInSelections() const;
    [[nodiscard]] SelectionSpans searchedSpans() const;
    [[nodiscard]] bool needsSearchJob() const;
    SearchJob* startSearchJob() TRANSOM_RETURNS_RETAINED;
    void finishSearchJob(SearchJob* job);
    [[nodiscard]] std::int64_t matchCount() const;
    // Whether there are more than are kept.
    [[nodiscard]] bool hasMoreMatches() const;
    [[nodiscard]] ByteRange match(std::int64_t index) const;
    // The first one that ends after a place, or `matchCount`.
    [[nodiscard]] std::int64_t firstMatchAfter(ByteOffset offset) const;
    // The one that's selected, or -1.
    [[nodiscard]] std::int64_t selectedMatch() const;
    // Selects the next match, or the one before, starting over at the end.
    SearchStep goToMatch(bool isBackward);
    // The first one at or after a place.
    SearchStep goToMatchFrom(ByteOffset offset);
    void selectMatches();
    // Replaces the match that's selected, and goes to the next one. When none is, it only goes there. In a regular
    // expression's replacement, `$1` and `${name}` stand for what those groups matched.
    SearchStep replaceMatch(const std::string& replacement);
    // Every one, as one undo step. Returns how many there were.
    std::int64_t replaceMatches(const std::string& replacement);

    // The document's changes to its lines that have a cursor, or part of a selection, by index.
    [[nodiscard]] std::vector<std::int64_t> lineChangesAtCursors() const;
    // Goes to the next change, or the one before, starting over at the end.
    SearchStep goToLineChange(bool isBackward);
    // Makes a change's lines what they were. False when it's no longer one of the document's, and then nothing is
    // done.
    bool putBack(const LineChange& change);
    // The same for all of those at the cursors, as one undo step. False when there are none.
    bool putBackAtCursors();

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
    // While each cursor has its turn.
    struct Turns {
        std::vector<Selection> before;
        std::vector<Selection> selections;
        std::int32_t primary = 0;
        // The one whose turn it is, or -1.
        std::int32_t current = -1;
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

    [[nodiscard]] std::string markdownPrefix(ByteOffset place) const;
    [[nodiscard]] ByteRange primaryRange() const;
    // Nothing isn't done, and is false.
    bool apply(const FormattedMarkdown* formatted, Document::EditKind kind);
    [[nodiscard]] MarkdownTables markdownTables(const std::string& text) const;
    [[nodiscard]] MarkdownCode markdownCode(const std::string& text) const;
    [[nodiscard]] MarkdownWritten markdownWritten(const std::string& text) const;
    bool replaceInPreview(const std::string& text, PreviewPlace place, Document::EditKind kind);
    void typeInParagraph(const std::string& text);
    [[nodiscard]] bool isPlainInPreview(const std::string& text, PreviewPlace place) const;
    [[nodiscard]] bool isPlainInPreview(const std::string& text, PreviewPlace place, ByteRange range) const;
    [[nodiscard]] bool isPlainAtEachCursor(const std::string& text, const PreviewPlaces& places) const;
    bool typeInWritten(const std::string& text);
    bool removeInWritten();
    bool insertWrittenParagraph();
    // The ends of a comment, which come with its start and can be typed over. False when it's neither.
    bool typeCommentEnd(const std::string& text);
    [[nodiscard]] bool isInSettings(ByteRange range, const std::string& with) const;
    [[nodiscard]] bool startsTable(ByteOffset place) const;
    void leaveImage();
    bool changeMarkdown(const std::function<std::vector<TextChange>(const MarkdownBlocks&)>& change);
    ~DocumentView();

    [[nodiscard]] const Rope& rope() const { return document_->text(); }
    // What's here of a line.
    [[nodiscard]] ArrivedLine arrivedLine(LineIndex line) const { return rope().arrivedLine(line); }

    // What the document tells it of a change. Selections can be left between a character's bytes, or
    // out of order, until `settleSelections`.
    void readLines();
    void startOver();
    // More of the text is here, from one place to another.
    void textArrived(ByteRange range);
    void linesChanged(const ChangedLines& lines, const LineEdit& edit);
    void moveSelections(ByteRange removed, std::int64_t inserted);
    // The same for those whose turn it isn't.
    void moveWaiting(ByteRange removed, std::int64_t inserted);
    void settleSelections();
    void takeSelections(const std::vector<Selection>& selections);
    [[nodiscard]] std::vector<std::pair<Place, Place>> places() const;
    void takePlaces(const std::vector<std::pair<Place, Place>>& places);

    void updateLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines);
    void updateLongLines(LineIndex first, std::int64_t removedNewlines, std::int64_t insertedNewlines,
                         const LineEdit& edit);
    [[nodiscard]] std::int64_t estimatedRows(std::int64_t length) const;
    [[nodiscard]] LineInfo infoOf(LineIndex line, std::int64_t length) const;
    [[nodiscard]] std::int64_t firstRow(LineIndex line) const;
    [[nodiscard]] LineTable::Location locate(std::int64_t row) const;
    // Until one that starts past `until`, when the line isn't wrapped. They're valid until the next call.
    std::span<const PieceStart> piecesOf(LineIndex line, const PieceStart& until);
    bool makeExact(LineIndex line);
    void rebuildFragments(double topRow, double rowsShown, double left, double right);
    void prepareLines(std::int64_t firstRow, std::int64_t lastRow);
    void findGuides(const std::vector<LineRange>& shown);
    [[nodiscard]] std::int32_t guidesOf(LineIndex line) const;
    void addFragment(LineIndex line, ByteRange bytes, std::int64_t row, double x, ByteOffset lineStart);

    void hide(const std::vector<Fold>& folds);
    // Takes note of which lines are folded, after that changed for some in a range.
    void hiddenChanged(LineRange lines);
    void restoreFolds();
    // The innermost block around a cursor that isn't folded yet.
    [[nodiscard]] std::optional<Fold> foldAround(LineIndex line) const;
    // Out of the lines that are folded, the way it was going.
    [[nodiscard]] ByteOffset pastFolded(ByteOffset offset, bool isForward) const;
    void putBack(const std::vector<std::int64_t>& indexes);
    SearchStep selectMatch(std::int64_t index, bool isStartingOver);
    [[nodiscard]] std::string replacementFor(ByteRange match, const std::string& with) const;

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
    // With what's folded into the last one, since the two look like one line.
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
    [[nodiscard]] ByteRange blockToComment(ByteRange range) const;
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
    FoldedLines folded_;
    // First lines of folds to make once the text has been parsed.
    std::vector<LineIndex> foldsToRestore_;
    // Of the lines on screen, by line.
    std::vector<std::pair<LineIndex, std::int32_t>> guides_;
    std::unique_ptr<MatchList> matches_;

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
    std::optional<Turns> turns_;
};

} // namespace transom
