#pragma once

#include <QByteArray>
#include <QByteArrayView>
#include <QJsonDocument>
#include <QString>

#include <optional>

namespace protocol {

// QJsonDocument accepts some bad input, and changes some good text, so everything from outside is
// read through this.
std::optional<QJsonDocument> parseStrictJson(const QByteArray& body);

// UTF-8 as a string for JSON. QString::fromUtf8 drops a leading U+FEFF, which is part of a text.
QString stringFromUtf8(QByteArrayView bytes);

} // namespace protocol
