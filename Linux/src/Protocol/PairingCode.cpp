#include "Protocol/PairingCode.h"

#include "Protocol/StrictJson.h"

#include <QJsonDocument>
#include <QRegularExpression>
#include <QTimeZone>

namespace protocol {

namespace {

std::optional<QByteArray> fromBase64Url(const QString& encoded) {
    static const QRegularExpression alphabet(QRegularExpression::anchoredPattern(QStringLiteral("[A-Za-z0-9_-]*")));
    QString joined = encoded;
    joined.remove(u'\r').remove(u'\n');
    if (joined.size() % 4 == 1 || !alphabet.match(joined).hasMatch()) {
        return std::nullopt;
    }
    return QByteArray::fromBase64(joined.toLatin1(), QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
}

// RFC 3339, which Qt's own reading is looser than.
std::optional<QDateTime> time(const QString& text) {
    static const QRegularExpression shape(QRegularExpression::anchoredPattern(
        QStringLiteral("[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})")));
    if (!shape.match(text).hasMatch()) {
        return std::nullopt;
    }
    QDateTime parsed = QDateTime::fromString(text, Qt::ISODateWithMs);
    if (!parsed.isValid()) {
        return std::nullopt;
    }
    return parsed;
}

// The 32 bytes of a SHA-256, in standard base64 with its padding.
bool isKeyHash(const QString& text) {
    static const QRegularExpression shape(QRegularExpression::anchoredPattern(QStringLiteral("[A-Za-z0-9+/]{43}=")));
    return shape.match(text).hasMatch();
}

} // namespace

PairingCode PairingCode::read(JsonFields& fields) {
    PairingCode code{.name = fields.string(u"name"),
                     .addresses = {},
                     .keyHash = fields.string(u"keyHash"),
                     .token = fields.string(u"token"),
                     .expiresAt = {}};
    const QJsonArray addresses = fields.array(u"addresses");
    for (const auto& address : addresses) {
        if (!address.isString() && !address.isNull()) {
            fields.spoil();
        }
        code.addresses.append(address.toString());
    }
    if (fields.has(u"expiresAt")) {
        const std::optional<QDateTime> expiresAt = time(fields.string(u"expiresAt"));
        if (!expiresAt) {
            fields.spoil();
        }
        code.expiresAt = expiresAt.value_or(QDateTime());
    }
    return code;
}

std::optional<PairingCode> PairingCode::decode(const QString& text) {
    const QString prefix = QStringLiteral("transom-pair-1.");
    const QString trimmed = text.trimmed();
    if (!trimmed.startsWith(prefix)) {
        return std::nullopt;
    }
    const std::optional<QByteArray> body = fromBase64Url(trimmed.sliced(prefix.size()));
    if (!body) {
        return std::nullopt;
    }
    const std::optional<QJsonDocument> document = parseStrictJson(*body);
    if (!document || !document->isObject()) {
        return std::nullopt;
    }
    std::optional<PairingCode> code = decoded<PairingCode>(document->object());
    const QDateTime never(QDate(1, 1, 1), QTime(0, 0), QTimeZone::UTC);
    if (!code || !isKeyHash(code->keyHash) || code->token.isEmpty() || code->addresses.isEmpty() ||
        !code->expiresAt.isValid() || code->expiresAt == never) {
        return std::nullopt;
    }
    return code;
}

} // namespace protocol
