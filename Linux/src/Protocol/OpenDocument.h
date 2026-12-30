#pragma once

#include "Protocol/DocumentMessages.h"
#include "Protocol/KeptEdits.h"
#include "Protocol/MessageEnvelope.h"
#include "TransomCore/ArrivingText.h"
#include "TransomCore/Rope.h"

#include <QJsonObject>
#include <QString>
#include <QStringList>

#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <optional>

namespace protocol {

// The most that's read or uploaded in one message.
inline constexpr qint64 kPieceSize = qint64{1} * 1024 * 1024;

using IdMaker = std::function<QString()>;

enum class TypingResult : std::uint8_t {
    Made,
    // The document's first text hasn't all arrived.
    NotReady,
    DoesNotFit,
};

// A request a document has to make, and what takes its answer.
struct DocumentRequest {
    QString method;
    QJsonObject params;
    AnswerHandler answer;
};

// An open file, with what was typed in it on top of the text shared with the runner.
class OpenDocument {
public:
    // A file with more bytes than `largest` is refused, unless that's 0.
    OpenDocument(QString path, IdMaker newId, qint64 largest)
        : path_(std::move(path)), newId_(std::move(newId)), largest_(largest) {}
    OpenDocument(const KeptDocument& kept, IdMaker newId);
    // Answer handlers point at the document.
    OpenDocument(const OpenDocument&) = delete;
    OpenDocument& operator=(const OpenDocument&) = delete;
    OpenDocument(OpenDocument&&) = delete;
    OpenDocument& operator=(OpenDocument&&) = delete;
    ~OpenDocument() = default;

    // What to show: the shared text with everything typed since. While it arrives, some of it is missing.
    [[nodiscard]] const transom::Rope& text() const { return text_; }
    [[nodiscard]] const transom::Rope& sharedText() const { return shared_.text; }
    // Everything else, with every conflict's other text that has arrived.
    [[nodiscard]] const DocumentState& state() const { return shared_.state; }
    // The ID of the document whose text is shared, which is empty until the first one has arrived.
    [[nodiscard]] const QString& documentId() const { return shared_.documentId; }
    // The document's ID on this connection.
    [[nodiscard]] const QString& followedId() const { return followedId_; }
    // The document that was already open for the same file, under another path, or null. It takes
    // this one's place.
    [[nodiscard]] const std::shared_ptr<OpenDocument>& sameAs() const { return sameAs_; }
    [[nodiscard]] const QString& path() const { return path_; }
    // Why the runner refused an edit, if it did. What was typed is still kept.
    [[nodiscard]] const std::optional<ProtocolError>& refusal() const { return refusal_; }

    // Someone is looking at a line. If it hasn't arrived, it's asked for next.
    void want(transom::LineIndex line);

    // Never waits. What it changed is sent by the session's next.
    TypingResult type(const Changes& changes);

    // A person's choices about the text they're looking at. Each is false while something typed is
    // still unanswered.
    bool resolve(const QStringList& conflictIds, const Changes& changes);
    // Throws away the unsaved edits.
    bool revert();
    // Changes the encoding the file is saved in, or reads it again as that one.
    bool setEncoding(const QString& encoding, bool reread);

    // Stops following the file, once everything typed in it has been answered.
    void close() { isClosing_ = true; }
    // Takes back a close that hasn't been asked for yet.
    void keepOpen() { isClosing_ = false; }
    // Tries again to open a file that was refused.
    void openAgain(qint64 largest);
    // Gives way to another document of the same file.
    void replaceWith(std::shared_ptr<OpenDocument> other);
    [[nodiscard]] bool isClosed() const { return isClosed_; }

    // The rest is for the session.
    std::optional<DocumentRequest> next(bool canClose);
    Problem changed(const DocumentChanged& changed);
    void disconnected();
    void takeState(const DocumentState& state);
    [[nodiscard]] bool hasUnanswered() const;
    // Whether the text on screen is the newest the client has been told of.
    [[nodiscard]] bool isSettled() const;
    // False until the first text has all arrived.
    [[nodiscard]] bool isLoaded() const { return isLoaded_; }
    [[nodiscard]] bool isFollowing() const { return step_ == Step::Follow; }
    [[nodiscard]] bool isOpening() const { return step_ == Step::Open || step_ == Step::Opening; }
    // Refused for a reason that asking again wouldn't change.
    [[nodiscard]] bool isStopped() const { return step_ == Step::Stopped; }
    // True once the runner has been asked to stop sending changes.
    [[nodiscard]] bool isLeaving() const { return isLeaving_; }
    // Restored from edits that don't fit their text, so nothing is done with them but keeping them.
    [[nodiscard]] bool isDamaged() const { return isDamaged_; }
    [[nodiscard]] KeptDocument kept() const;

private:
    enum class Step : std::uint8_t {
        Open,
        Opening,
        Upload,
        Follow,
        // The runner refused an edit for a reason that sending it again wouldn't change.
        Stopped,
    };

    // A text arriving in pieces, either a version of the document or a conflict's other text.
    struct Arriving {
        TextVersion version{};
        QString conflictId;
        transom::ArrivingText text;
    };

    struct Upload {
        QString documentId;
        QString uploadId;
        transom::ByteOffset offset;
        bool keep = false;
        bool isAsked = false;
    };

    // A choice a person made looking at the current text.
    struct Choice {
        QString method;
        QJsonObject params;
    };

    DocumentRequest nextOpen();
    std::optional<DocumentRequest> nextUpload();
    std::optional<DocumentRequest> nextPiece(const std::shared_ptr<Arriving>& arriving);
    bool choose(const QString& method, const QJsonObject& params);
    Problem opened(const MessageEnvelope& envelope);
    Problem uploaded(const MessageEnvelope& envelope);
    Problem edited(const MessageEnvelope& envelope);
    Problem chosen(const MessageEnvelope& envelope);
    Problem pieceArrived(const std::shared_ptr<Arriving>& arriving, const transom::TextPiece& asked,
                         const MessageEnvelope& envelope);
    void pieceRefused(const std::shared_ptr<Arriving>& arriving, const ProtocolError& refusal);
    Problem take(const std::optional<Merged>& merged);
    void startReading(const OpenResult& result);
    void finishReading();
    void refuse(const ProtocolError& refusal);
    void remember(const std::vector<Conflict>& conflicts);
    void fillConflicts();

    QString path_;
    IdMaker newId_;
    qint64 largest_ = 0;
    // The shared text keeps its own ID until the text that replaces it has all arrived, so an edit
    // never names a version of the wrong one.
    QString followedId_;
    SharedText shared_;
    // Each conflict's other text, since the runner sends it only once.
    std::map<QString, SentText> others_;
    std::optional<WaitingEdit> waiting_;
    // Made to the text that waiting makes.
    Changes typed_;
    transom::Rope text_;
    std::shared_ptr<Arriving> reading_;
    std::deque<std::shared_ptr<Arriving>> unread_;
    std::optional<Upload> upload_;
    std::optional<Choice> choice_;
    std::optional<ProtocolError> refusal_;
    std::shared_ptr<OpenDocument> sameAs_;
    Step step_ = Step::Open;
    bool isSent_ = false;
    // False until the first text has all arrived.
    bool isLoaded_ = false;
    // True once a change was ignored that no answer is about to bring.
    bool isBehind_ = false;
    bool isClosing_ = false;
    bool isLeaving_ = false;
    bool isClosed_ = false;
    bool isDamaged_ = false;
};

} // namespace protocol
