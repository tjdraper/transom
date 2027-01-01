#pragma once

#include "TransomCore/Comparing.h"
#include "TransomCore/FoldedLines.h"
#include "TransomCore/Language.h"
#include "TransomCore/ParseJob.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"
#include "TransomCore/Styles.h"
#include "TransomCore/SwiftBridging.h"

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace transom {
class Document;
class DocumentView;
class Highlighter;
class LineChanges;
} // namespace transom

// Swift only finds these outside a namespace.
void transomRetainDocument(transom::Document* document);
void transomReleaseDocument(transom::Document* document);

namespace transom {

enum class LineEnding : std::uint8_t { Lf, CrLf };

// What pressing Tab types, and how wide a tab in the file is.
struct Indentation {
    bool usesTabs = false;
    int columns = 4;
    int tabColumns = 4;
    friend bool operator==(const Indentation& left, const Indentation& right) {
        return left.usesTabs == right.usesTabs && left.columns == right.columns && left.tabColumns == right.tabColumns;
    }
};

// What saving a file does to its text first.
struct SaveRules {
    bool trimsLineEnds = false;
    bool endsWithNewline = false;
    bool convertsLineEndings = false;
    LineEnding lineEnding = LineEnding::Lf;
};

// Why a file is saved: someone asked, or it's saved automatically once they pause in typing or go elsewhere.
enum class SaveReason : std::uint8_t { Asked, Paused, Left };

// What saving has to change in a text. Finding that reads all of it, which can be done on any thread.
class SaveScan {
public:
    static SaveScan of(const Rope& text, const SaveRules& rules);

private:
    friend class Document;

    [[nodiscard]] static bool hasOnlyEndings(const Rope& text, LineEnding ending);
    [[nodiscard]] static std::vector<ByteRange> trailingSpaces(const Rope& text);

    Rope text_;
    SaveRules rules_;
    // The whole text with the right line endings, when it hadn't.
    std::optional<Rope> converted_;
    // In that text.
    std::vector<ByteRange> trailingSpaces_;
};

// Replaces `range` of the text as it was just before.
struct TextChange {
    ByteRange range;
    std::string text;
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

// A file's text, with its undo. Each editor that shows it has a `DocumentView` of its own.
class TRANSOM_SHARED_REFERENCE(transomRetainDocument, transomReleaseDocument) Document {
public:
    static Document* create() TRANSOM_RETURNS_RETAINED;
    Document(const Document&) = delete;
    Document& operator=(const Document&) = delete;
    Document(Document&&) = delete;
    Document& operator=(Document&&) = delete;

    // Starts over, with nothing to undo.
    void setText(std::string text);
    // The same. Some of it can still be missing.
    void showText(const Rope& text);
    // The same text again, with more of it here, from one place to another.
    void takeArrived(const Rope& text, ByteRange range);
    // Reads the line endings and indentation the text uses, once all of it is here.
    void readFormat();
    [[nodiscard]] std::string string() const { return text_.string(); }
    [[nodiscard]] const Rope& text() const { return text_; }
    // The same for Swift, which can't take a reference.
    [[nodiscard]] Rope currentText() const { return text_; }

    // What was typed, undone, and redone in any view since the list was last cleared, in the order it
    // happened.
    [[nodiscard]] std::int32_t pendingChangeCount() const { return static_cast<std::int32_t>(pendingChanges_.size()); }
    [[nodiscard]] TextChange pendingChange(std::int32_t index) const;
    void clearPendingChanges() { pendingChanges_.clear(); }

    // Changes made by another program or device. All of them count in the text before any is made, in
    // order. Together they're one undo step, and aren't pending changes.
    void addArriving(ByteRange range, const std::string& text);
    void applyArriving();
    // The same, for a whole new text.
    void replaceFromElsewhere(const Rope& text);

    [[nodiscard]] LineEnding lineEnding() const { return lineEnding_; }
    void convertLineEndings(LineEnding ending);
    [[nodiscard]] Indentation indentation() const { return indentation_; }
    void setIndentation(Indentation indentation) { indentation_ = indentation; }
    // Makes the text as it should be saved. Undo takes it back along with the edit before it.
    void prepareToSave(const SaveRules& rules) {
        commitMarkedText();
        prepareToSave(SaveScan::of(text_, rules), SaveReason::Asked);
    }
    // The same, from a scan of its text. False when the text has changed since, and then nothing is done.
    //
    // After a pause, lines with a cursor keep their spaces, since someone is still typing there. An automatic save
    // changes nothing while there's something to redo, which any change would throw away.
    bool prepareToSave(const SaveScan& scan, SaveReason reason);

    // Colors the text as this language, from the start. Call it once all of the text is here.
    void highlight(Language language);
    [[nodiscard]] Language language() const { return language_; }
    // Whether laying out a view found more to parse than fits between two frames. Then run the job on
    // another thread, hand it back, and lay the views out again. Until then, what's on screen keeps the
    // styles it has.
    [[nodiscard]] bool needsParseJob() const;
    ParseJob* startParseJob() TRANSOM_RETURNS_RETAINED;
    void finishParseJob(ParseJob* job);
    // The spans of a line, in bytes from its start.
    [[nodiscard]] std::vector<StyleSpan> styles(LineIndex line);
    // The last line hidden by folding what starts on this one.
    [[nodiscard]] std::optional<LineIndex> foldEnd(LineIndex line) const;

    // The lines that differ from another text, such as the last commit's, kept as this one changes. When comparing
    // takes too long to do between two frames, there's a job to run on another thread and hand back, and until then
    // the changes there were stay with their text. Call it once all of the text is here.
    void compareWith(const Rope& before);
    void stopComparing();
    [[nodiscard]] bool isComparing() const;
    [[nodiscard]] Rope comparedText() const;
    [[nodiscard]] bool needsCompareJob() const;
    CompareJob* startCompareJob() TRANSOM_RETURNS_RETAINED;
    void finishCompareJob(CompareJob* job);
    [[nodiscard]] std::int64_t lineChangeCount() const;
    [[nodiscard]] LineChange lineChange(std::int64_t index) const;
    // The first one that ends after a line, or that removed what was in front of it, or `lineChangeCount`.
    [[nodiscard]] std::int64_t firstLineChangeReaching(LineIndex line) const;
    // The line to mark a change at. Lines that were removed from the end can be past the last one there is.
    [[nodiscard]] LineIndex markedLine(const LineChange& change) const;
    // What to replace, and with what, to put a change's lines back. That can include the newline in front of them.
    [[nodiscard]] ByteRange bytesOf(const LineChange& change) const;
    [[nodiscard]] Rope textBefore(const LineChange& change) const;

    // The language of the character at `offset`, which can be another one inside the file's own.
    [[nodiscard]] Language languageAt(ByteOffset offset);
    // The bracket that belongs with the one at `offset`.
    [[nodiscard]] std::optional<ByteOffset> matchingBracket(ByteOffset offset);
    [[nodiscard]] bool isBetweenJsxTags(ByteOffset offset);

    [[nodiscard]] std::int64_t byteCount() const { return text_.byteCount(); }
    [[nodiscard]] std::int64_t lines() const { return text_.lineCount(); }
    [[nodiscard]] LineIndex lineOf(ByteOffset offset) const { return text_.line(offset); }
    [[nodiscard]] ByteOffset startOf(LineIndex line) const { return text_.lineStart(line); }
    [[nodiscard]] ByteOffset endOf(LineIndex line) const { return text_.lineEnd(line); }
    // Cut short when it's long, since only a line that names a program is of any use.
    [[nodiscard]] std::string firstLine() const;
    // Before the line's ending, whichever kind it is.
    [[nodiscard]] ByteOffset visibleEnd(LineIndex line) const;

    [[nodiscard]] bool canUndo() const { return !undo_.empty(); }
    [[nodiscard]] bool canRedo() const { return !redo_.empty(); }

    // Whether an input method is composing text in any view.
    [[nodiscard]] bool isComposing() const { return composing_ != nullptr; }
    void commitMarkedText();

    [[nodiscard]] Utf16Offset utf16(ByteOffset offset) const { return text_.utf16(offset); }
    [[nodiscard]] ByteOffset byte(Utf16Offset offset) const { return text_.byte(offset); }
    [[nodiscard]] std::int64_t utf16Count() const { return text_.metrics().utf16Units; }
    [[nodiscard]] std::u16string utf16Text(Utf16Range range) const;

private:
    friend class DocumentView;
    friend class SaveScan;
    friend void ::transomRetainDocument(Document* document);
    friend void ::transomReleaseDocument(Document* document);

    struct LoggedChange {
        ByteRange range;
        Rope text;
    };
    struct Change {
        ByteOffset start;
        Rope removed;
        Rope inserted;
    };
    // The last two join the step before them, whatever kind that was. Following is part of what was just
    // typed, and Tidying is what saving did after it.
    enum class EditKind : std::uint8_t { Typing, Deleting, Other, Following, Tidying };
    struct Transaction {
        std::vector<Change> changes;
        // Those of the view it was made in, which the view it's undone in takes. Empty when it wasn't
        // made in one, and then every view's stay with their text.
        std::vector<Selection> selectionsBefore;
        std::vector<Selection> selectionsAfter;
        EditKind kind = EditKind::Other;
        // For a change to every line's ending, where selections stay by line and not by offset.
        bool keepsLines = false;
    };

    Document();
    ~Document();

    static std::string_view lineBreak(LineEnding ending);
    static std::string withLineEndings(std::string_view text, LineEnding ending);

    // Every view's selections move with the text, apart from those of `editor`, which sets its own.
    // `settleViews` has to come after the last of several.
    void applyChange(ByteRange removed, const Rope& inserted, const DocumentView* editor);
    // Also remembers it as a pending change.
    void edit(ByteRange removed, const Rope& inserted, const DocumentView* editor);
    void editKeepingLines(ByteRange removed, const Rope& inserted);
    void settleViews();
    void record(Transaction transaction);
    // Has what's recorded until `finishCollecting` be one step.
    void startCollecting() { collected_.emplace(); }
    void finishCollecting(std::vector<Selection> selectionsBefore, std::vector<Selection> selectionsAfter);
    void undo(DocumentView& view);
    void redo(DocumentView& view);
    void remake(const Transaction& transaction, bool isUndoing, DocumentView& view);
    // Before an edit in `view`, which takes the place of what's being composed there.
    void endComposing(DocumentView& view);

    // Whether highlighting it would slow everything down, as with a minified file.
    [[nodiscard]] bool isTooLargeToHighlight() const;
    // Whether there's only indentation in front of a place in its line.
    [[nodiscard]] bool isBeforeCode(ByteOffset offset) const;
    void highlightChange(const Rope& before, ByteRange removed, std::int64_t inserted);
    void prepareStyles(LineIndex first, LineIndex end);
    // Ranges in order, with more than one when lines between them are folded.
    void prepareStyles(const std::vector<LineRange>& shown);
    [[nodiscard]] std::vector<StyleSpan> preparedStyles(LineIndex line) const;
    // Whether something that can be folded starts in a line whose styles are prepared.
    [[nodiscard]] bool startsFold(LineIndex line) const;
    // Those that start in some lines, by line, with the outermost of each.
    [[nodiscard]] std::vector<Fold> foldsIn(LineRange lines) const;
    // Whether all that was edited has been parsed.
    [[nodiscard]] bool hasCurrentTree() const;

    [[nodiscard]] ByteRange lineRange(LineIndex line) const { return {text_.lineStart(line), text_.lineEnd(line)}; }
    void readLineEnding();
    void replaceKeepingLines(const Rope& text);
    [[nodiscard]] bool isInString(ByteOffset offset);
    // In any view, in order. Both ends of what's selected count.
    [[nodiscard]] std::vector<LineIndex> linesWithCursors() const;

    std::atomic<int> references_{1};
    Rope text_;
    LineEnding lineEnding_ = LineEnding::Lf;
    Indentation indentation_;
    Language language_;
    // Nothing for plain text, or a file that's too large.
    std::unique_ptr<Highlighter> highlighter_;
    std::unique_ptr<LineChanges> lineChanges_;
    std::vector<LoggedChange> pendingChanges_;
    std::vector<LoggedChange> arriving_;
    std::vector<Transaction> undo_;
    std::vector<Transaction> redo_;
    // What's to be one step, while it's being made.
    std::optional<std::vector<Transaction>> collected_;
    // Each keeps the document, and takes itself off the list when it goes.
    std::vector<DocumentView*> views_;
    DocumentView* composing_ = nullptr;
};

} // namespace transom
