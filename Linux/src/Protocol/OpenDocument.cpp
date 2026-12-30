#include "Protocol/OpenDocument.h"

#include "Protocol/ChangeSplitting.h"

#include <QByteArrayView>
#include <QCryptographicHash>

#include <algorithm>

namespace protocol {

namespace {

QString hashOf(const transom::Rope& text) {
    QCryptographicHash hash(QCryptographicHash::Sha256);
    for (transom::ByteOffset offset{0}; offset < text.endOffset();) {
        const transom::Rope::Chunk chunk = text.chunk(offset);
        hash.addData(QByteArrayView(chunk.text.data(), static_cast<qsizetype>(chunk.text.size())));
        offset = chunk.start + static_cast<std::int64_t>(chunk.text.size());
    }
    return QString::fromLatin1(hash.result().toBase64());
}

// Where the upload's piece from start ends, which is never inside a code point.
transom::ByteOffset pieceEnd(const transom::Rope& text, transom::ByteOffset start) {
    return text.boundary(std::min(start + kPieceSize, text.endOffset()));
}

} // namespace

OpenDocument::OpenDocument(const KeptDocument& kept, IdMaker newId)
    : path_(kept.path), newId_(std::move(newId)), shared_(kept.shared), waiting_(kept.waiting), typed_(kept.typed),
      text_(kept.shared.text), isLoaded_(true) {
    followedId_ = kept.shared.documentId;
    if (std::optional<transom::Rope> text = kept.text()) {
        text_ = std::move(*text);
    } else {
        isDamaged_ = true;
    }
}

void OpenDocument::want(transom::LineIndex line) {
    if (reading_) {
        reading_->text.want(line);
    }
}

void OpenDocument::openAgain(qint64 largest) {
    disconnected();
    largest_ = largest;
}

TypingResult OpenDocument::type(const Changes& changes) {
    if (!isLoaded_ || isDamaged_) {
        return TypingResult::NotReady;
    }
    std::optional<transom::Rope> text = applied(text_, changes);
    if (!text) {
        return TypingResult::DoesNotFit;
    }
    text_ = std::move(*text);
    typed_ = composed(std::move(typed_), changes);
    if (reading_) {
        reading_.reset();
        isBehind_ = true;
    }
    return TypingResult::Made;
}

bool OpenDocument::resolve(const QStringList& conflictIds, const Changes& changes) {
    const ResolveRequest request{
        .documentId = shared_.documentId, .version = shared_.version, .conflictIds = conflictIds, .changes = changes};
    return choose(QStringLiteral("document/resolve"), request.toJson());
}

bool OpenDocument::revert() {
    const VersionRequest request{.documentId = shared_.documentId, .version = shared_.version};
    return choose(QStringLiteral("document/revert"), request.toJson());
}

bool OpenDocument::setEncoding(const QString& encoding, bool reread) {
    const EncodingRequest request{
        .documentId = shared_.documentId, .version = shared_.version, .encoding = encoding, .reread = reread};
    return choose(QStringLiteral("document/setEncoding"), request.toJson());
}

bool OpenDocument::choose(const QString& method, const QJsonObject& params) {
    if (!isSettled() || choice_) {
        return false;
    }
    refusal_.reset();
    choice_ = Choice{.method = method, .params = params};
    return true;
}

void OpenDocument::replaceWith(std::shared_ptr<OpenDocument> other) {
    other->keepOpen();
    sameAs_ = std::move(other);
    isClosed_ = true;
}

bool OpenDocument::hasUnanswered() const {
    return (waiting_ && !waiting_->changes.empty()) || !typed_.empty();
}

bool OpenDocument::isSettled() const {
    return step_ == Step::Follow && isLoaded_ && !waiting_ && typed_.empty() && !isBehind_ && !reading_;
}

KeptDocument OpenDocument::kept() const {
    return {.path = path_, .shared = shared_, .waiting = waiting_, .typed = typed_};
}

void OpenDocument::disconnected() {
    step_ = Step::Open;
    isClosed_ = isClosed_ || ((isClosing_ || isLeaving_) && !hasUnanswered());
    isLeaving_ = false;
    isSent_ = false;
    isBehind_ = false;
    reading_.reset();
    unread_.clear();
    upload_.reset();
    choice_.reset();
    refusal_.reset();
    if (waiting_ && waiting_->changes.empty()) {
        waiting_.reset();
    }
}

std::optional<DocumentRequest> OpenDocument::next(bool canClose) {
    if (isDamaged_) {
        return std::nullopt;
    }
    switch (step_) {
    case Step::Open:
        return nextOpen();
    case Step::Upload:
        return nextUpload();
    case Step::Follow:
        break;
    case Step::Stopped:
        isClosed_ = isClosing_ && !hasUnanswered();
        return std::nullopt;
    case Step::Opening:
        return std::nullopt;
    }
    const bool isLeft = isClosing_ && canClose && !hasUnanswered();
    if (!isLeft) {
        for (const std::shared_ptr<Arriving>& arriving : {reading_, unread_.empty() ? nullptr : unread_.front()}) {
            if (std::optional<DocumentRequest> request = nextPiece(arriving)) {
                return request;
            }
        }
    }
    if (!waiting_ && isLoaded_ && !reading_ && (!typed_.empty() || isBehind_)) {
        SplitChanges split = splitChanges(typed_, kEditWeightLimit);
        waiting_ = WaitingEdit{.editId = newId_(), .changes = std::move(split.first)};
        typed_ = std::move(split.rest);
    }
    if (waiting_ && !isSent_) {
        isSent_ = true;
        const EditRequest request{.documentId = shared_.documentId,
                                  .version = shared_.version,
                                  .editId = waiting_->editId,
                                  .changes = waiting_->changes};
        return DocumentRequest{.method = QStringLiteral("document/edit"),
                               .params = request.toJson(),
                               .answer = [this](const MessageEnvelope& envelope) { return edited(envelope); }};
    }
    if (choice_) {
        DocumentRequest request{.method = choice_->method,
                                .params = choice_->params,
                                .answer = [this](const MessageEnvelope& envelope) { return chosen(envelope); }};
        choice_.reset();
        return request;
    }
    if (isLeft) {
        isClosing_ = false;
        isLeaving_ = true;
        return DocumentRequest{.method = QStringLiteral("document/close"),
                               .params = CloseRequest{.documentId = followedId_}.toJson(),
                               .answer = [this](const MessageEnvelope&) -> Problem {
                                   isClosed_ = true;
                                   return std::nullopt;
                               }};
    }
    return std::nullopt;
}

DocumentRequest OpenDocument::nextOpen() {
    step_ = Step::Opening;
    OpenRequest request{.path = path_, .have = std::nullopt, .largest = isLoaded_ ? 0 : largest_};
    if (isLoaded_) {
        request.have = Have{.documentId = shared_.documentId, .version = shared_.version, .hash = hashOf(shared_.text)};
    }
    return {.method = QStringLiteral("document/open"),
            .params = request.toJson(),
            .answer = [this](const MessageEnvelope& envelope) { return opened(envelope); }};
}

Problem OpenDocument::opened(const MessageEnvelope& envelope) {
    if (envelope.error) {
        refuse(*envelope.error);
        return std::nullopt;
    }
    const std::optional<OpenResult> result = resultOf<OpenResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    followedId_ = result->documentId;
    if (!isLoaded_) {
        step_ = Step::Follow;
        startReading(*result);
        takeState(result->state);
        return std::nullopt;
    }

    const bool hadUnsaved = shared_.state.unsaved || !shared_.state.conflicts.empty();
    const bool isNew = result->documentId != shared_.documentId;
    const bool isGone = result->text.isSent && !result->text.text;
    const bool needsBase = !result->from && hasUnanswered();
    if (isGone || (isNew && hadUnsaved) || needsBase) {
        step_ = Step::Upload;
        upload_ = Upload{
            .documentId = result->documentId, .uploadId = {}, .offset = {0}, .keep = isGone || (isNew && hadUnsaved)};
        remember(result->state.conflicts);
        return std::nullopt;
    }

    step_ = Step::Follow;
    takeState(result->state);
    if (!result->from) {
        startReading(*result);
        return std::nullopt;
    }
    shared_.documentId = result->documentId;
    shared_.version = *result->from;
    return take(Merged{.version = result->version, .changes = result->changes});
}

std::optional<DocumentRequest> OpenDocument::nextUpload() {
    if (!upload_ || upload_->isAsked) {
        return std::nullopt;
    }
    upload_->isAsked = true;
    const transom::ByteOffset end = pieceEnd(shared_.text, upload_->offset);
    UploadRequest request{.documentId = upload_->documentId,
                          .uploadId = upload_->uploadId,
                          .text =
                              QByteArray::fromStdString(shared_.text.string({.start = upload_->offset, .end = end})),
                          .conflicts = {}};
    upload_->offset = end;
    if (end == shared_.text.endOffset()) {
        request.done = true;
        if (upload_->keep) {
            request.keep = true;
            request.unsaved = shared_.state.unsaved;
            request.conflicts = shared_.state.conflicts;
        }
    }
    return DocumentRequest{.method = QStringLiteral("document/upload"),
                           .params = request.toJson(),
                           .answer = [this](const MessageEnvelope& envelope) { return uploaded(envelope); }};
}

Problem OpenDocument::uploaded(const MessageEnvelope& envelope) {
    if (envelope.error) {
        refuse(*envelope.error);
        return std::nullopt;
    }
    const std::optional<UploadResult> result = resultOf<UploadResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    if (!upload_) {
        return std::nullopt;
    }
    if (!result->state) {
        upload_->uploadId = result->uploadId;
        upload_->isAsked = false;
        return std::nullopt;
    }
    shared_.documentId = upload_->documentId;
    shared_.version = result->version;
    upload_.reset();
    step_ = Step::Follow;
    takeState(*result->state);
    return take(result->merged);
}

Problem OpenDocument::edited(const MessageEnvelope& envelope) {
    if (envelope.error) {
        refuse(*envelope.error);
        return std::nullopt;
    }
    const std::optional<EditResult> result = resultOf<EditResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    if (!waiting_) {
        return QStringLiteral("an edit that wasn't waiting was answered");
    }
    std::optional<transom::Rope> text = applied(shared_.text, waiting_->changes);
    if (!text) {
        return QStringLiteral("the waiting edit doesn't fit the shared text");
    }
    shared_.text = std::move(*text);
    shared_.version = result->version;
    waiting_.reset();
    isSent_ = false;
    takeState(result->state);
    return take(result->merged);
}

Problem OpenDocument::chosen(const MessageEnvelope& envelope) {
    if (envelope.error) {
        refusal_ = envelope.error;
        return std::nullopt;
    }
    const std::optional<EditResult> result = resultOf<EditResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    takeState(result->state);
    return take(result->merged);
}

Problem OpenDocument::changed(const DocumentChanged& changed) {
    if (step_ != Step::Follow) {
        // A conflict's other text is sent only once.
        remember(changed.state.conflicts);
        return std::nullopt;
    }
    takeState(changed.state);
    if (changed.from == changed.version) {
        return std::nullopt;
    }
    if (changed.from != shared_.version) {
        // An unanswered edit's answer brings this. With none, the client has to ask.
        isBehind_ = isBehind_ || !waiting_;
        return std::nullopt;
    }
    return take(Merged{.version = changed.version, .changes = changed.changes});
}

// Makes changes from elsewhere, or ignores them when there's something typed on top.
Problem OpenDocument::take(const std::optional<Merged>& merged) {
    if (!merged) {
        isBehind_ = false;
        return std::nullopt;
    }
    if (waiting_) {
        return std::nullopt;
    }
    if (!typed_.empty() || reading_) {
        isBehind_ = true;
        return std::nullopt;
    }
    isBehind_ = false;
    if (!merged->changes && merged->version != shared_.version) {
        reading_ = std::make_shared<Arriving>(Arriving{.version = merged->version, .conflictId = {}, .text = {}});
        return std::nullopt;
    }
    std::optional<transom::Rope> text = applied(shared_.text, merged->changes.value_or(Changes{}));
    if (!text) {
        return QStringLiteral("a change doesn't fit the shared text");
    }
    shared_.text = std::move(*text);
    shared_.version = merged->version;
    text_ = shared_.text;
    return std::nullopt;
}

void OpenDocument::startReading(const OpenResult& result) {
    const transom::Rope beginning = transom::Rope::fromText(result.text.text.value_or(QByteArray()).toStdString());
    reading_ = std::make_shared<Arriving>(
        Arriving{.version = result.version, .conflictId = {}, .text = {result.size.value, result.lines, beginning}});
    if (!isLoaded_) {
        text_ = reading_->text.text();
    }
    finishReading();
}

void OpenDocument::finishReading() {
    if (!reading_ || !reading_->text.isWhole()) {
        return;
    }
    shared_.documentId = followedId_;
    shared_.text = reading_->text.text();
    shared_.version = reading_->version;
    text_ = shared_.text;
    reading_.reset();
    isLoaded_ = true;
}

std::optional<DocumentRequest> OpenDocument::nextPiece(const std::shared_ptr<Arriving>& arriving) {
    const transom::TextPiece piece = arriving ? arriving->text.next() : transom::TextPiece{};
    if (!piece.isNeeded) {
        return std::nullopt;
    }
    const ReadRequest request{
        .documentId = followedId_, .version = arriving->version, .conflictId = arriving->conflictId, .piece = piece};
    return DocumentRequest{.method = QStringLiteral("document/read"),
                           .params = request.toJson(),
                           .answer = [this, arriving, piece](const MessageEnvelope& envelope) {
                               return pieceArrived(arriving, piece, envelope);
                           }};
}

Problem OpenDocument::pieceArrived(const std::shared_ptr<Arriving>& arriving, const transom::TextPiece& asked,
                                   const MessageEnvelope& envelope) {
    const bool isReading = reading_ == arriving;
    if (!isReading && (unread_.empty() || unread_.front() != arriving)) {
        // Something was typed since, or another piece was refused.
        return std::nullopt;
    }
    if (envelope.error) {
        pieceRefused(arriving, *envelope.error);
        return std::nullopt;
    }
    const std::optional<ReadResult> result = resultOf<ReadResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    const transom::Rope piece = transom::Rope::fromText(result->text.toStdString());
    if (!arriving->text.take(asked, result->offset, result->line, result->size.value, piece)) {
        return QStringLiteral("a piece of a text can't be where it says it is");
    }
    if (isReading) {
        if (!isLoaded_) {
            text_ = arriving->text.text();
        }
        finishReading();
    } else if (arriving->text.isWhole()) {
        unread_.pop_front();
        others_[arriving->conflictId] = {.isSent = true,
                                         .text = QByteArray::fromStdString(arriving->text.text().string())};
        fillConflicts();
    }
    return std::nullopt;
}

void OpenDocument::pieceRefused(const std::shared_ptr<Arriving>& arriving, const ProtocolError& refusal) {
    if (reading_ == arriving) {
        reading_.reset();
        refuse(refusal);
        return;
    }
    if (!unread_.empty() && unread_.front() == arriving) {
        unread_.pop_front();
    }
}

// Nothing typed is ever dropped for an error. Opening the document again sorts out a version or a
// document the runner no longer has.
void OpenDocument::refuse(const ProtocolError& refusal) {
    isSent_ = false;
    if (step_ == Step::Follow && (refusal.code == ErrorCode::VersionGone || refusal.code == ErrorCode::NotFound)) {
        disconnected();
        return;
    }
    step_ = Step::Stopped;
    refusal_ = refusal;
}

void OpenDocument::takeState(const DocumentState& state) {
    remember(state.conflicts);
    shared_.state = state;
    path_ = state.path;
    fillConflicts();
}

void OpenDocument::remember(const std::vector<Conflict>& conflicts) {
    for (const Conflict& conflict : conflicts) {
        if (!conflict.other.isSent) {
            continue;
        }
        others_[conflict.conflictId] = conflict.other;
        if (!conflict.other.text) {
            unread_.push_back(
                std::make_shared<Arriving>(Arriving{.version = {}, .conflictId = conflict.conflictId, .text = {}}));
        }
    }
}

void OpenDocument::fillConflicts() {
    for (Conflict& conflict : shared_.state.conflicts) {
        const auto found = others_.find(conflict.conflictId);
        conflict.other = found == others_.end() ? SentText{} : found->second;
    }
}

} // namespace protocol
