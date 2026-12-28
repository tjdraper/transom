#include "Protocol/SignInProof.h"

#include <QCryptographicHash>
#include <QStringList>

namespace protocol {

QString keyHash(const QByteArray& publicKey) {
    return QString::fromLatin1(QCryptographicHash::hash(publicKey, QCryptographicHash::Sha256).toBase64());
}

QByteArray signInText(const QString& keyHash, const QString& deviceId, const QString& nonce) {
    return QStringList{QStringLiteral("transom-sign-in-v1"), keyHash, deviceId, nonce}.join(u'\n').toUtf8();
}

} // namespace protocol
