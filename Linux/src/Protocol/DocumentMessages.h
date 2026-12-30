#pragma once

#include "Protocol/DocumentState.h"
#include "Protocol/ProtocolError.h"
#include "Protocol/TextChanges.h"
#include "TransomCore/ArrivingText.h"

#include <QByteArray>
#include <QJsonObject>
#include <QString>
#include <QStringList>

#include <optional>
#include <vector>

// What a client and a runner say about open documents, and saving them.
namespace protocol {

// The text a client already shares with the runner.
struct Have {
    QString documentId;
    TextVersion version{};
    QString hash;

    [[nodiscard]] QJsonObject toJson() const;
};

struct OpenRequest {
    QString path;
    std::optional<Have> have;
    // The most bytes to open without asking a person, or 0.
    qint64 largest = 0;

    [[nodiscard]] QJsonObject toJson() const;
};

// Has the text's start, or the changes since the text the client has.
struct OpenResult {
    QString documentId;
    TextVersion version{};
    transom::ByteOffset size;
    qint64 lines = 0;
    SentText text;
    std::optional<TextVersion> from;
    // Nothing when they're too many to send, or when there's no from.
    std::optional<Changes> changes;
    DocumentState state;

    static OpenResult read(JsonFields& fields);
};

// Part of a version's text, or of a conflict's other text.
struct ReadRequest {
    QString documentId;
    TextVersion version{};
    QString conflictId;
    transom::TextPiece piece;

    [[nodiscard]] QJsonObject toJson() const;
};

struct ReadResult {
    transom::ByteOffset offset;
    transom::LineIndex line;
    QByteArray text;
    transom::ByteOffset size;

    static ReadResult read(JsonFields& fields);
};

struct CloseRequest {
    QString documentId;

    [[nodiscard]] QJsonObject toJson() const;
};

// A text the runner no longer has, in pieces.
struct UploadRequest {
    QString documentId;
    QString uploadId;
    QByteArray text;
    bool done = false;
    bool keep = false;
    bool unsaved = false;
    std::vector<Conflict> conflicts;

    [[nodiscard]] QJsonObject toJson() const;
};

// Takes a client from its own text to the merged one.
struct Merged {
    TextVersion version{};
    // Nothing when they're too many to send, and the client reads the version instead.
    std::optional<Changes> changes;

    static Merged read(JsonFields& fields);
};

// Has the upload's ID until its last piece, and then what an edit's answer has.
struct UploadResult {
    QString uploadId;
    TextVersion version{};
    std::optional<DocumentState> state;
    std::optional<Merged> merged;

    static UploadResult read(JsonFields& fields);
};

struct EditRequest {
    QString documentId;
    TextVersion version{};
    QString editId;
    Changes changes;

    [[nodiscard]] QJsonObject toJson() const;
};

// Has the version of the client's own text.
struct EditResult {
    TextVersion version{};
    DocumentState state;
    std::optional<Merged> merged;

    static EditResult read(JsonFields& fields);
};

struct ResolveRequest {
    QString documentId;
    TextVersion version{};
    QStringList conflictIds;
    Changes changes;

    [[nodiscard]] QJsonObject toJson() const;
};

// One text of a document.
struct VersionRequest {
    QString documentId;
    TextVersion version{};

    [[nodiscard]] QJsonObject toJson() const;
};

struct EncodingRequest {
    QString documentId;
    TextVersion version{};
    QString encoding;
    bool reread = false;

    [[nodiscard]] QJsonObject toJson() const;
};

// A change someone else made.
struct DocumentChanged {
    QString documentId;
    TextVersion from{};
    TextVersion version{};
    // Nothing when they're too many to send.
    std::optional<Changes> changes;
    Source by;
    DocumentState state;

    static DocumentChanged read(JsonFields& fields);
};

struct SaveRequest {
    std::vector<VersionRequest> documents;

    [[nodiscard]] QJsonObject toJson() const;
};

// How saving one document went.
struct SavedDocument {
    std::optional<DocumentState> state;
    std::optional<ProtocolError> error;

    static SavedDocument read(JsonFields& fields);
};

// The documents in the order they were given.
struct SaveResult {
    std::vector<SavedDocument> documents;

    static SaveResult read(JsonFields& fields);
};

} // namespace protocol
