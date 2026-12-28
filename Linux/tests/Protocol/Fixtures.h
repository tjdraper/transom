#pragma once

#include "Protocol/StrictJson.h"

#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>

// A file in Protocol/fixtures, or an empty object when it can't be read, which each test refuses.
inline QJsonObject fixture(const QString& path) {
    QFile file(QStringLiteral(FIXTURES "/") + path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return protocol::parseStrictJson(file.readAll()).value_or(QJsonDocument()).object();
}
