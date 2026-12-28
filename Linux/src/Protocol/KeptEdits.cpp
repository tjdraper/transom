#include "Protocol/KeptEdits.h"

#include "Protocol/StrictJson.h"

#include <QJsonArray>
#include <QJsonDocument>

namespace protocol {

SharedText SharedText::read(JsonFields& fields) {
    fields.require({u"documentId", u"version", u"text", u"state"});
    return {.documentId = fields.string(u"documentId"),
            .version = versionField(fields, u"version"),
            .text = transom::Rope::fromText(fields.string(u"text").toStdString()),
            .state = field<DocumentState>(fields, u"state")};
}

QJsonObject SharedText::toJson() const {
    return {{QStringLiteral("documentId"), documentId},
            {QStringLiteral("version"), static_cast<qint64>(version)},
            {QStringLiteral("text"), stringFromUtf8(text.string())},
            {QStringLiteral("state"), state.toJson()}};
}

WaitingEdit WaitingEdit::read(JsonFields& fields) {
    fields.require({u"editId", u"changes"});
    return {.editId = fields.string(u"editId"), .changes = listField<Change>(fields, u"changes")};
}

QJsonObject WaitingEdit::toJson() const {
    return {{QStringLiteral("editId"), editId}, {QStringLiteral("changes"), jsonList(changes)}};
}

std::optional<transom::Rope> KeptDocument::text() const {
    transom::Rope text = shared.text;
    if (waiting) {
        std::optional<transom::Rope> sent = applied(text, waiting->changes);
        if (!sent) {
            return std::nullopt;
        }
        text = std::move(*sent);
    }
    return applied(text, typed);
}

KeptDocument KeptDocument::read(JsonFields& fields) {
    fields.require({u"path", u"shared", u"typed"});
    return {.path = fields.string(u"path"),
            .shared = field<SharedText>(fields, u"shared"),
            .waiting = optionalField<WaitingEdit>(fields, u"waiting"),
            .typed = listField<Change>(fields, u"typed")};
}

QJsonObject KeptDocument::toJson() const {
    return {{QStringLiteral("path"), path},
            {QStringLiteral("shared"), shared.toJson()},
            {QStringLiteral("waiting"), waiting ? QJsonValue(waiting->toJson()) : QJsonValue(QJsonValue::Null)},
            {QStringLiteral("typed"), jsonList(typed)}};
}

QByteArray keptToJson(const std::vector<KeptDocument>& kept) {
    return QJsonDocument(jsonList(kept)).toJson(QJsonDocument::Compact);
}

std::optional<std::vector<KeptDocument>> keptFromJson(const QByteArray& body) {
    const std::optional<QJsonDocument> document = parseStrictJson(body);
    if (!document || !document->isArray()) {
        return std::nullopt;
    }
    std::vector<KeptDocument> kept;
    const QJsonArray array = document->array();
    for (const auto& item : array) {
        std::optional<KeptDocument> one = decoded<KeptDocument>(item);
        if (!one || !one->text()) {
            return std::nullopt;
        }
        kept.push_back(std::move(*one));
    }
    return kept;
}

} // namespace protocol
