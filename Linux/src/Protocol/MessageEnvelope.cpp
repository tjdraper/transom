#include "Protocol/MessageEnvelope.h"

#include "Protocol/StrictJson.h"

#include <QJsonDocument>
#include <QJsonObject>

namespace protocol {

QByteArray MessageEnvelope::toJson() const {
    QJsonObject object{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")}};
    if (id) {
        object.insert(QStringLiteral("id"), *id);
    }
    if (!method.isEmpty()) {
        object.insert(QStringLiteral("method"), method);
    }
    if (!params.isUndefined()) {
        object.insert(QStringLiteral("params"), params);
    }
    if (!result.isUndefined()) {
        object.insert(QStringLiteral("result"), result);
    }
    if (error) {
        object.insert(QStringLiteral("error"), error->toJson());
    }
    return QJsonDocument(object).toJson(QJsonDocument::Compact);
}

std::optional<MessageEnvelope> MessageEnvelope::decode(const QByteArray& body) {
    qsizetype start = 0;
    while (start < body.size() && QByteArrayView(" \t\r\n").contains(body[start])) {
        ++start;
    }
    // Qt would skip a byte order mark here.
    if (start == body.size() || body[start] != '{') {
        return std::nullopt;
    }
    const std::optional<QJsonDocument> document = parseStrictJson(body);
    if (!document || !document->isObject()) {
        return std::nullopt;
    }
    JsonFields fields(document->object());
    // Only its type matters.
    fields.string(u"jsonrpc");
    MessageEnvelope envelope{.id = std::nullopt,
                             .method = fields.string(u"method"),
                             .params = fields.value(u"params"),
                             .result = fields.value(u"result"),
                             .error = optionalField<ProtocolError>(fields, u"error")};
    if (fields.has(u"id")) {
        envelope.id = fields.integer(u"id");
    }
    if (!fields.isGood()) {
        return std::nullopt;
    }
    return envelope;
}

Problem unreadAnswer(const MessageEnvelope& envelope) {
    if (envelope.error) {
        return envelope.error->message;
    }
    return QStringLiteral("an answer couldn't be read");
}

} // namespace protocol
