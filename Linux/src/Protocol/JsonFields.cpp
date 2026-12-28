#include "Protocol/JsonFields.h"

namespace protocol {

std::optional<qint64> exactInteger(const QJsonValue& value) {
    // Only a number that isn't a whole one gives back whichever default it's asked with.
    if (!value.isDouble() || value.toInteger(0) != value.toInteger(1)) {
        return std::nullopt;
    }
    return value.toInteger();
}

bool JsonFields::has(QStringView key) const {
    const QJsonValue found = object_.value(key);
    return !found.isUndefined() && !found.isNull();
}

void JsonFields::require(std::initializer_list<QStringView> keys) {
    for (const QStringView key : keys) {
        if (!has(key)) {
            spoil();
        }
    }
}

void JsonFields::requireKey(QStringView key) {
    if (value(key).isUndefined()) {
        spoil();
    }
}

QString JsonFields::string(QStringView key) {
    if (has(key) && !value(key).isString()) {
        spoil();
    }
    return value(key).toString();
}

qint64 JsonFields::integer(QStringView key) {
    if (!has(key)) {
        return 0;
    }
    const std::optional<qint64> number = exactInteger(value(key));
    if (!number) {
        spoil();
    }
    return number.value_or(0);
}

bool JsonFields::boolean(QStringView key) {
    if (has(key) && !value(key).isBool()) {
        spoil();
    }
    return value(key).toBool();
}

QJsonArray JsonFields::array(QStringView key) {
    if (has(key) && !value(key).isArray()) {
        spoil();
    }
    return value(key).toArray();
}

} // namespace protocol
