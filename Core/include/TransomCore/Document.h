#pragma once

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
} // namespace transom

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
    // Adds the next part of a text that's still arriving.
    void append(const std::string& text);
    // Reads the line endings and indentation the text uses, once all of it is here.
    void readFormat();
    [[nodiscard]] std::string string() const { return text_.string(); }
    [[nodiscard]] const Rope& text() const { return text_; }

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
    void replaceFromElsewhere(const std::string& text);

    [[nodiscard]] LineEnding lineEnding() const { return lineEnding_; }
    void convertLineEndings(LineEnding ending);
    [[nodiscard]] Indentation indentation() const { return indentation_; }
    void setIndentation(Indentation indentation) { indentation_ = indentation; }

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
    [[nodiscard]] std::optional<LineIndex> foldEnd(LineIndex line);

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
    void undo(DocumentView& view);
    void redo(DocumentView& view);
    void remake(const Transaction& transaction, bool isUndoing, DocumentView& view);
    // Before an edit in `view`, which takes the place of what's being composed there.
    void endComposing(DocumentView& view);

    // Whether highlighting it would slow everything down, as with a minified file.
    [[nodiscard]] bool isTooLargeToHighlight() const;
    void highlightChange(const Rope& before, ByteRange removed, std::int64_t inserted);
    void prepareStyles(LineIndex first, LineIndex end);
    [[nodiscard]] std::vector<StyleSpan> preparedStyles(LineIndex line) const;

    [[nodiscard]] ByteRange lineRange(LineIndex line) const { return {text_.lineStart(line), text_.lineEnd(line)}; }
    [[nodiscard]] bool isInsideCharacter(ByteOffset offset) const;

    std::atomic<int> references_{1};
    Rope text_;
    LineEnding lineEnding_ = LineEnding::Lf;
    Indentation indentation_;
    Language language_;
    // Nothing for plain text, or a file that's too large.
    std::unique_ptr<Highlighter> highlighter_;
    std::vector<LoggedChange> pendingChanges_;
    std::vector<LoggedChange> arriving_;
    std::vector<Transaction> undo_;
    std::vector<Transaction> redo_;
    // Each keeps the document, and takes itself off the list when it goes.
    std::vector<DocumentView*> views_;
    DocumentView* composing_ = nullptr;
};

} // namespace transom
