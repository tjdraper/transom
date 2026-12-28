#pragma once

#include "Protocol/JsonFields.h"

#include <QDateTime>
#include <QString>
#include <QStringList>

#include <optional>

namespace protocol {

// What a new device needs to find a runner, check its key, and pair.
struct PairingCode {
    QString name;
    QStringList addresses;
    QString keyHash;
    QString token;
    QDateTime expiresAt;

    static PairingCode read(JsonFields& fields);
    // Reads the text a person pastes, with any space around it left out. Nothing for text that isn't
    // a whole pairing code.
    static std::optional<PairingCode> decode(const QString& text);
};

} // namespace protocol
