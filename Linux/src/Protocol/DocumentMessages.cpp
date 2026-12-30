#include "Protocol/DocumentMessages.h"

#include "Protocol/StrictJson.h"

#include <QJsonArray>

namespace protocol {

namespace {

qint64 number(TextVersion version) {
    return static_cast<qint64>(version);
}

std::optional<Changes> changesField(JsonFields& fields) {
    if (!fields.has(u"changes")) {
        return std::nullopt;
    }
    return listField<Change>(fields, u"changes");
}

} // namespace

QJsonObject Have::toJson() const {
    return {{QStringLiteral("documentId"), documentId},
            {QStringLiteral("version"), number(version)},
            {QStringLiteral("hash"), hash}};
}

QJsonObject OpenRequest::toJson() const {
    QJsonObject object{{QStringLiteral("path"), path}};
    if (have) {
        object.insert(QStringLiteral("have"), have->toJson());
    }
    if (largest > 0) {
        object.insert(QStringLiteral("largest"), largest);
    }
    return object;
}

OpenResult OpenResult::read(JsonFields& fields) {
    fields.require({u"documentId", u"version", u"size", u"lines", u"state"});
    // The text, or the changes to the one the client has.
    if (fields.has(u"from")) {
        fields.requireKey(u"changes");
    } else {
        fields.requireKey(u"text");
    }
    OpenResult result{.documentId = fields.string(u"documentId"),
                      .version = versionField(fields, u"version"),
                      .size = {fields.integer(u"size")},
                      .lines = fields.integer(u"lines"),
                      .text = SentText::read(fields, u"text", fields),
                      .from = std::nullopt,
                      .changes = changesField(fields),
                      .state = field<DocumentState>(fields, u"state")};
    if (fields.has(u"from")) {
        result.from = versionField(fields, u"from");
    }
    return result;
}

QJsonObject ReadRequest::toJson() const {
    QJsonObject object{{QStringLiteral("documentId"), documentId}, {QStringLiteral("length"), qint64{piece.length}}};
    if (piece.isByLine) {
        object.insert(QStringLiteral("line"), qint64{piece.line.value});
    } else {
        object.insert(QStringLiteral("offset"), qint64{piece.start.value});
    }
    if (version != TextVersion{}) {
        object.insert(QStringLiteral("version"), number(version));
    }
    if (!conflictId.isEmpty()) {
        object.insert(QStringLiteral("conflictId"), conflictId);
    }
    return object;
}

ReadResult ReadResult::read(JsonFields& fields) {
    fields.require({u"offset", u"line", u"text", u"size"});
    return {.offset = {fields.integer(u"offset")},
            .line = {fields.integer(u"line")},
            .text = fields.string(u"text").toUtf8(),
            .size = {fields.integer(u"size")}};
}

QJsonObject CloseRequest::toJson() const {
    return {{QStringLiteral("documentId"), documentId}};
}

QJsonObject UploadRequest::toJson() const {
    QJsonObject object{{QStringLiteral("documentId"), documentId}, {QStringLiteral("text"), stringFromUtf8(text)}};
    if (!uploadId.isEmpty()) {
        object.insert(QStringLiteral("uploadId"), uploadId);
    }
    if (done) {
        object.insert(QStringLiteral("done"), true);
    }
    if (keep) {
        object.insert(QStringLiteral("keep"), true);
    }
    if (unsaved) {
        object.insert(QStringLiteral("unsaved"), true);
    }
    if (!conflicts.empty()) {
        object.insert(QStringLiteral("conflicts"), jsonList(conflicts));
    }
    return object;
}

Merged Merged::read(JsonFields& fields) {
    fields.require({u"version"});
    fields.requireKey(u"changes");
    return {.version = versionField(fields, u"version"), .changes = changesField(fields)};
}

UploadResult UploadResult::read(JsonFields& fields) {
    if (fields.has(u"state")) {
        fields.require({u"version"});
    } else {
        fields.require({u"uploadId"});
    }
    return {.uploadId = fields.string(u"uploadId"),
            .version = versionField(fields, u"version"),
            .state = optionalField<DocumentState>(fields, u"state"),
            .merged = optionalField<Merged>(fields, u"merged")};
}

QJsonObject EditRequest::toJson() const {
    return {{QStringLiteral("documentId"), documentId},
            {QStringLiteral("version"), number(version)},
            {QStringLiteral("editId"), editId},
            {QStringLiteral("changes"), jsonList(changes)}};
}

EditResult EditResult::read(JsonFields& fields) {
    fields.require({u"version", u"state"});
    return {.version = versionField(fields, u"version"),
            .state = field<DocumentState>(fields, u"state"),
            .merged = optionalField<Merged>(fields, u"merged")};
}

QJsonObject ResolveRequest::toJson() const {
    return {{QStringLiteral("documentId"), documentId},
            {QStringLiteral("version"), number(version)},
            {QStringLiteral("conflictIds"), QJsonArray::fromStringList(conflictIds)},
            {QStringLiteral("changes"), jsonList(changes)}};
}

QJsonObject VersionRequest::toJson() const {
    return {{QStringLiteral("documentId"), documentId}, {QStringLiteral("version"), number(version)}};
}

QJsonObject EncodingRequest::toJson() const {
    QJsonObject object{{QStringLiteral("documentId"), documentId},
                       {QStringLiteral("version"), number(version)},
                       {QStringLiteral("encoding"), encoding}};
    if (reread) {
        object.insert(QStringLiteral("reread"), true);
    }
    return object;
}

DocumentChanged DocumentChanged::read(JsonFields& fields) {
    fields.require({u"documentId", u"from", u"version", u"by", u"state"});
    fields.requireKey(u"changes");
    return {.documentId = fields.string(u"documentId"),
            .from = versionField(fields, u"from"),
            .version = versionField(fields, u"version"),
            .changes = changesField(fields),
            .by = field<Source>(fields, u"by"),
            .state = field<DocumentState>(fields, u"state")};
}

QJsonObject SaveRequest::toJson() const {
    return {{QStringLiteral("documents"), jsonList(documents)}};
}

SavedDocument SavedDocument::read(JsonFields& fields) {
    if (!fields.has(u"error")) {
        fields.require({u"state"});
    }
    return {.state = optionalField<DocumentState>(fields, u"state"),
            .error = optionalField<ProtocolError>(fields, u"error")};
}

SaveResult SaveResult::read(JsonFields& fields) {
    fields.require({u"documents"});
    return {.documents = listField<SavedDocument>(fields, u"documents")};
}

} // namespace protocol
