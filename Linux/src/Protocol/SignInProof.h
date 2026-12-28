#pragma once

#include <QByteArray>
#include <QString>

namespace protocol {

// The hash a device pins: the SHA-256 of a public key's uncompressed X9.63 form.
QString keyHash(const QByteArray& publicKey);

// What a device signs to sign in.
QByteArray signInText(const QString& keyHash, const QString& deviceId, const QString& nonce);

} // namespace protocol
