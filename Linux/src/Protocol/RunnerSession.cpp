#include "Protocol/RunnerSession.h"

#include "Protocol/DocumentMessages.h"
#include "Protocol/SignInProof.h"

#include <algorithm>
#include <utility>

namespace protocol {

namespace {
// The first try, and the three the spec allows after it.
constexpr int kSavesAtMost = 1 + 3;
} // namespace

RunnerSession::RunnerSession(SessionOptions options, const std::vector<KeptDocument>& kept)
    : options_(std::move(options)) {
    for (const KeptDocument& document : kept) {
        documents_.push_back(std::make_shared<OpenDocument>(document, options_.newId));
    }
}

void RunnerSession::disconnected() {
    phase_ = Phase::Disconnected;
    nonce_.clear();
    answers_.clear();
    asked_.clear();
    saving_.clear();
    isSaving_ = false;
    for (const auto& document : documents_) {
        document->disconnected();
    }
    std::erase_if(documents_, [](const auto& document) { return document->isClosed(); });
}

qint64 RunnerSession::request(const QString& method, const QJsonObject& params) {
    asked_.push_back(numbered(method, params));
    return nextId_;
}

void RunnerSession::cancel(qint64 id) {
    asked_.push_back({.method = QStringLiteral("cancel"), .params = QJsonObject{{QStringLiteral("id"), id}}});
}

std::shared_ptr<OpenDocument> RunnerSession::open(const QString& path, qint64 largest) {
    for (const auto& document : documents_) {
        if (document->path() == path && !document->isLeaving()) {
            document->keepOpen();
            if (document->isStopped()) {
                document->openAgain(largest);
            }
            return document;
        }
    }
    documents_.push_back(std::make_shared<OpenDocument>(path, options_.newId, largest));
    return documents_.back();
}

std::shared_ptr<OpenDocument> RunnerSession::document(const QString& documentId) const {
    const auto found = std::ranges::find_if(documents_, [&](const auto& document) {
        return (document->followedId() == documentId || document->documentId() == documentId) && !document->isLeaving();
    });
    return found == documents_.end() ? nullptr : *found;
}

void RunnerSession::save(const std::vector<std::shared_ptr<OpenDocument>>& documents) {
    for (const auto& document : documents) {
        if (document) {
            saving_.push_back({.document = document});
        }
    }
}

std::vector<KeptDocument> RunnerSession::kept() const {
    std::vector<KeptDocument> kept;
    for (const auto& document : documents_) {
        if (document->hasUnanswered()) {
            kept.push_back(document->kept());
        }
    }
    return kept;
}

std::vector<MessageEnvelope> RunnerSession::received() {
    return std::exchange(received_, {});
}

Outgoing RunnerSession::next() {
    switch (phase_) {
    case Phase::Disconnected:
    case Phase::Greeting:
    case Phase::SigningIn:
        return {};
    case Phase::Connected: {
        phase_ = Phase::Greeting;
        const Hello hello{.protocol = ProtocolVersions::current(),
                          .features = {},
                          .client = options_.client,
                          .interactive = options_.interactive};
        return send(QStringLiteral("hello"), hello.toJson(),
                    [this](const MessageEnvelope& envelope) { return greeted(envelope); });
    }
    case Phase::Greeted:
        if (agreement_ != ProtocolAgreement::Compatible) {
            return {};
        }
        if (options_.identity && !options_.identity->deviceId.isEmpty()) {
            return signIn(*options_.identity);
        }
        return nextAsked();
    case Phase::Ready:
        break;
    }
    if (Outgoing asked = nextAsked(); asked.message) {
        return asked;
    }
    // A file being opened can turn out to be one that's closing, whose close would stop both.
    const bool canClose = std::ranges::none_of(documents_, [](const auto& document) { return document->isOpening(); });
    for (const auto& document : documents_) {
        if (std::optional<DocumentRequest> request = document->next(canClose)) {
            if (request->method == u"document/open") {
                return send(request->method, request->params,
                            [this, document, answer = std::move(request->answer)](const MessageEnvelope& envelope) {
                                return openedOnce(document, answer, envelope);
                            });
            }
            // The handler keeps the document alive, even once the session has let go of it.
            return send(request->method, request->params,
                        [document, answer = std::move(request->answer)](const MessageEnvelope& envelope) {
                            return answer(envelope);
                        });
        }
    }
    std::erase_if(documents_, [](const auto& document) { return document->isClosed(); });
    return nextSave();
}

Problem RunnerSession::receive(const MessageEnvelope& envelope) {
    if (envelope.id) {
        const auto found = answers_.find(*envelope.id);
        if (found == answers_.end()) {
            return std::nullopt;
        }
        const AnswerHandler answer = std::move(found->second);
        answers_.erase(found);
        if (answer) {
            return answer(envelope);
        }
        received_.push_back(envelope);
        return std::nullopt;
    }
    if (envelope.method == u"document/changed") {
        const std::optional<DocumentChanged> changed = decoded<DocumentChanged>(envelope.params);
        if (!changed) {
            return QStringLiteral("document/changed couldn't be read");
        }
        if (const auto found = document(changed->documentId)) {
            return found->changed(*changed);
        }
        return std::nullopt;
    }
    received_.push_back(envelope);
    return std::nullopt;
}

MessageEnvelope RunnerSession::numbered(const QString& method, const QJsonObject& params) {
    ++nextId_;
    return {.id = nextId_, .method = method, .params = params};
}

Outgoing RunnerSession::send(const QString& method, const QJsonObject& params, AnswerHandler answer) {
    MessageEnvelope envelope = numbered(method, params);
    answers_[nextId_] = std::move(answer);
    return {.message = std::move(envelope), .problem = std::nullopt};
}

Outgoing RunnerSession::nextAsked() {
    if (asked_.empty()) {
        return {};
    }
    MessageEnvelope envelope = std::move(asked_.front());
    asked_.pop_front();
    if (envelope.id) {
        AnswerHandler answer;
        if (envelope.method == u"pairing/pair") {
            answer = [this](const MessageEnvelope& response) { return paired(response); };
        }
        answers_[*envelope.id] = std::move(answer);
    }
    return {.message = std::move(envelope), .problem = std::nullopt};
}

Problem RunnerSession::greeted(const MessageEnvelope& envelope) {
    const std::optional<HelloResult> result = resultOf<HelloResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    agreement_ = ProtocolVersions::agreement(ProtocolVersions::current(), result->protocol);
    nonce_ = result->nonce;
    phase_ = result->signedIn && agreement_ == ProtocolAgreement::Compatible ? Phase::Ready : Phase::Greeted;
    return std::nullopt;
}

Outgoing RunnerSession::signIn(const Identity& identity) {
    const std::optional<QString> signature =
        identity.sign ? identity.sign(signInText(identity.keyHash, identity.deviceId, nonce_)) : std::nullopt;
    if (!signature) {
        return {.message = std::nullopt, .problem = QStringLiteral("signing in failed")};
    }
    phase_ = Phase::SigningIn;
    const SignIn request{.deviceId = identity.deviceId, .signature = *signature};
    return send(QStringLiteral("auth/signIn"), request.toJson(), [this](const MessageEnvelope& envelope) -> Problem {
        if (!resultOf<SignInResult>(envelope)) {
            return unreadAnswer(envelope);
        }
        phase_ = Phase::Ready;
        return std::nullopt;
    });
}

Problem RunnerSession::paired(const MessageEnvelope& envelope) {
    received_.push_back(envelope);
    if (envelope.isRefused() || !options_.identity) {
        return std::nullopt;
    }
    const std::optional<PairResult> result = resultOf<PairResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    options_.identity->deviceId = result->deviceId;
    return std::nullopt;
}

Problem RunnerSession::openedOnce(const std::shared_ptr<OpenDocument>& document, const AnswerHandler& answer,
                                  const MessageEnvelope& envelope) {
    Problem problem = answer(envelope);
    if (problem || document->hasUnanswered() || !document->isFollowing()) {
        return problem;
    }
    const auto found = std::ranges::find_if(documents_, [&](const auto& other) {
        return other != document && !other->isLeaving() && other->followedId() == document->followedId();
    });
    if (found == documents_.end()) {
        return std::nullopt;
    }
    const std::shared_ptr<OpenDocument>& other = *found;
    document->replaceWith(other);
    for (Saving& saving : saving_) {
        if (saving.document == document) {
            saving.document = other;
        }
    }
    // Last, since it moves what other refers to.
    std::erase(documents_, document);
    return std::nullopt;
}

// Every document being saved goes in one request, once all of them are ready for it.
Outgoing RunnerSession::nextSave() {
    if (isSaving_) {
        return {};
    }
    // A conflict has to be settled first, which the document's state already shows.
    std::erase_if(saving_, [](const Saving& saving) {
        const OpenDocument& document = *saving.document;
        return document.isClosed() || document.isStopped() || document.isDamaged() ||
               !document.state().conflicts.empty() || saving.tries == kSavesAtMost;
    });
    if (saving_.empty() ||
        !std::ranges::all_of(saving_, [](const Saving& saving) { return saving.document->isSettled(); })) {
        return {};
    }
    SaveRequest request;
    for (Saving& saving : saving_) {
        ++saving.tries;
        const KeptDocument document = saving.document->kept();
        request.documents.push_back({.documentId = document.shared.documentId, .version = document.shared.version});
    }
    isSaving_ = true;
    return send(QStringLiteral("documents/save"), request.toJson(),
                [this, sent = saving_.size()](const MessageEnvelope& envelope) {
                    isSaving_ = false;
                    return saved(envelope, sent);
                });
}

Problem RunnerSession::saved(const MessageEnvelope& envelope, std::size_t sent) {
    const auto split = saving_.begin() + static_cast<std::ptrdiff_t>(std::min(sent, saving_.size()));
    const std::vector<Saving> answered(saving_.begin(), split);
    saving_.erase(saving_.begin(), split);
    if (envelope.isRefused()) {
        received_.push_back(envelope);
        return std::nullopt;
    }
    const std::optional<SaveResult> result = resultOf<SaveResult>(envelope);
    if (!result) {
        return unreadAnswer(envelope);
    }
    if (result->documents.size() != answered.size()) {
        return QStringLiteral("%1 documents were saved, and %2 answered")
            .arg(answered.size())
            .arg(result->documents.size());
    }
    bool isRefused = false;
    for (std::size_t index = 0; index < answered.size(); ++index) {
        const SavedDocument& saved = result->documents[index];
        if (saved.state) {
            answered[index].document->takeState(*saved.state);
        } else if (saved.error && saved.error->code == ErrorCode::OutOfDate) {
            saving_.push_back(answered[index]);
        } else {
            isRefused = true;
        }
    }
    if (isRefused) {
        received_.push_back(envelope);
    }
    return std::nullopt;
}

} // namespace protocol
