#include "Protocol/ExchangeNames.h"

#include <QJsonArray>
#include <QJsonObject>

#include <optional>

namespace {

std::optional<QString> nameIn(const QJsonValue& value) {
    const QJsonObject object = value.toObject();
    if (object.size() != 1 || !object.value(u"$").isString()) {
        return std::nullopt;
    }
    return object.value(u"$").toString();
}

} // namespace

QJsonValue ExchangeNames::filled(const QJsonValue& value) {
    if (const std::optional<QString> name = nameIn(value)) {
        return values_.try_emplace(*name, QStringLiteral("made-up-") + *name).first->second;
    }
    if (value.isObject()) {
        QJsonObject object = value.toObject();
        for (auto member : object) {
            member = filled(member);
        }
        return object;
    }
    if (value.isArray()) {
        QJsonArray array;
        const QJsonArray elements = value.toArray();
        for (const auto& element : elements) {
            array.append(filled(element));
        }
        return array;
    }
    return value;
}

bool ExchangeNames::matches(const QJsonValue& want, const QJsonValue& got) {
    if (const std::optional<QString> name = nameIn(want)) {
        return values_.try_emplace(*name, got).first->second == got;
    }
    if (want.isObject()) {
        const QJsonObject wanted = want.toObject();
        const QJsonObject object = got.toObject();
        if (!got.isObject() || object.size() != wanted.size()) {
            return false;
        }
        for (auto member = wanted.begin(); member != wanted.end(); ++member) {
            if (!object.contains(member.key()) || !matches(member.value(), object.value(member.key()))) {
                return false;
            }
        }
        return true;
    }
    if (want.isArray()) {
        const QJsonArray wanted = want.toArray();
        const QJsonArray array = got.toArray();
        if (!got.isArray() || array.size() != wanted.size()) {
            return false;
        }
        for (qsizetype index = 0; index < wanted.size(); ++index) {
            if (!matches(wanted[index], array[index])) {
                return false;
            }
        }
        return true;
    }
    return want == got;
}
