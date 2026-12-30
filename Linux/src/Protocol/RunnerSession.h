#pragma once

#include "Protocol/ConnectionMessages.h"
#include "Protocol/KeptEdits.h"
#include "Protocol/MessageEnvelope.h"
#include "Protocol/OpenDocument.h"
#include "Protocol/ProtocolVersions.h"

#include <QByteArray>
#include <QJsonObject>
#include <QString>

#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <vector>

namespace protocol {

// A paired device's ID, the runner's key it pinned, and its own key.
struct Identity {
    QString deviceId;
    QString keyHash;
    // The signature in base64, or nothing when the key couldn't be used.
    std::function<std::optional<QString>(const QByteArray&)> sign;
};

// What a session says of itself, and where it gets random IDs.
struct SessionOptions {
    ClientInfo client;
    bool interactive = false;
    // Null on the Unix socket. A device that's still pairing has no device ID yet.
    std::shared_ptr<Identity> identity;
    IdMaker newId;
};

struct Outgoing {
    std::optional<MessageEnvelope> message;
    Problem problem;
};

// A client's side of the conversation with one runner, across lost connections. It never touches
// the network: whoever holds the connection sends what next() returns, and passes on what arrives
// with receive().
class RunnerSession {
public:
    // Starts with no connection, and the documents kept from an earlier session.
    explicit RunnerSession(SessionOptions options, const std::vector<KeptDocument>& kept = {});
    // Answer handlers point at the session.
    RunnerSession(const RunnerSession&) = delete;
    RunnerSession& operator=(const RunnerSession&) = delete;
    RunnerSession(RunnerSession&&) = delete;
    RunnerSession& operator=(RunnerSession&&) = delete;
    ~RunnerSession() = default;

    // Starts a new conversation on a new connection.
    void connected() { phase_ = Phase::Connected; }
    // Drops what was waiting for an answer, and keeps every document.
    void disconnected();

    // Whether the runner and this client can work together, once it's known.
    [[nodiscard]] std::optional<ProtocolAgreement> agreement() const { return agreement_; }

    // Asks for something the session doesn't ask for by itself. Its answer comes from received().
    qint64 request(const QString& method, const QJsonObject& params);
    // Stops a request that hasn't been answered.
    void cancel(qint64 id);

    // Follows a file. One that's open already is given back, and one that turns out to be open under
    // another path says so with sameAs. A file with more bytes than `largest` is refused, unless that's 0.
    std::shared_ptr<OpenDocument> open(const QString& path, qint64 largest = 0);
    // Finds an open document by its ID, or null.
    [[nodiscard]] std::shared_ptr<OpenDocument> document(const QString& documentId) const;
    // Saves documents once everything typed in them has been answered. One that can't be saved is
    // left out, which its state or refusal explains, and a lost connection forgets the rest.
    void save(const std::vector<std::shared_ptr<OpenDocument>>& documents);

    // What has to be on this computer's disk for nothing typed to be lost, whenever the app is
    // killed. It's written after every call that changes a document.
    [[nodiscard]] std::vector<KeptDocument> kept() const;
    // The messages since it was last called that the session leaves to its caller.
    std::vector<MessageEnvelope> received();

    // The next message to send, if one is due.
    Outgoing next();
    // Takes a message from the runner. A problem means the conversation can't go on, and the
    // connection should be closed.
    Problem receive(const MessageEnvelope& envelope);

private:
    enum class Phase : std::uint8_t { Disconnected, Connected, Greeting, Greeted, SigningIn, Ready };

    struct Saving {
        std::shared_ptr<OpenDocument> document;
        int tries = 0;
    };

    MessageEnvelope numbered(const QString& method, const QJsonObject& params);
    Outgoing send(const QString& method, const QJsonObject& params, AnswerHandler answer);
    Outgoing nextAsked();
    Outgoing nextSave();
    Outgoing signIn(const Identity& identity);
    // Leaves one document for each file, since the runner sends this connection only one set of
    // changes.
    Problem openedOnce(const std::shared_ptr<OpenDocument>& document, const AnswerHandler& answer,
                       const MessageEnvelope& envelope);
    Problem greeted(const MessageEnvelope& envelope);
    Problem paired(const MessageEnvelope& envelope);
    Problem saved(const MessageEnvelope& envelope, std::size_t sent);

    SessionOptions options_;
    Phase phase_ = Phase::Disconnected;
    QString nonce_;
    std::optional<ProtocolAgreement> agreement_;
    qint64 nextId_ = 0;
    // An empty handler leaves the answer to the caller.
    std::map<qint64, AnswerHandler> answers_;
    std::deque<MessageEnvelope> asked_;
    std::vector<std::shared_ptr<OpenDocument>> documents_;
    std::vector<Saving> saving_;
    bool isSaving_ = false;
    std::vector<MessageEnvelope> received_;
};

} // namespace protocol
