#include "Protocol/DocumentState.h"

#include "Protocol/StrictJson.h"

namespace protocol {

TextVersion versionField(JsonFields& fields, QStringView key) {
    return static_cast<TextVersion>(fields.integer(key));
}

SentText SentText::read(const JsonFields& object, QStringView key, JsonFields& owner) {
    const QJsonValue value = object.value(key);
    if (value.isUndefined()) {
        return {};
    }
    if (value.isNull()) {
        return {.isSent = true, .text = std::nullopt};
    }
    if (!value.isString()) {
        owner.spoil();
    }
    return {.isSent = true, .text = value.toString().toUtf8()};
}

void SentText::write(QJsonObject& object, const QString& key) const {
    if (!isSent) {
        return;
    }
    object.insert(key, text ? QJsonValue(stringFromUtf8(*text)) : QJsonValue(QJsonValue::Null));
}

Source Source::read(JsonFields& fields) {
    fields.require({u"kind"});
    return {.kind = fields.string(u"kind"), .name = fields.string(u"name")};
}

QJsonObject Source::toJson() const {
    QJsonObject object{{QStringLiteral("kind"), kind}};
    if (!name.isEmpty()) {
        object.insert(QStringLiteral("name"), name);
    }
    return object;
}

Conflict Conflict::read(JsonFields& fields) {
    fields.require({u"conflictId", u"start", u"end", u"from"});
    return {.conflictId = fields.string(u"conflictId"),
            .start = {fields.integer(u"start")},
            .end = {fields.integer(u"end")},
            .other = SentText::read(fields, u"other", fields),
            .from = field<Source>(fields, u"from")};
}

QJsonObject Conflict::toJson() const {
    QJsonObject object{{QStringLiteral("conflictId"), conflictId},
                       {QStringLiteral("start"), qint64{start.value}},
                       {QStringLiteral("end"), qint64{end.value}},
                       {QStringLiteral("from"), from.toJson()}};
    other.write(object, QStringLiteral("other"));
    return object;
}

DocumentState DocumentState::read(JsonFields& fields) {
    fields.require({u"path", u"file", u"writable", u"encoding", u"unsaved", u"conflicts"});
    return {.path = fields.string(u"path"),
            .file = fields.string(u"file"),
            .writable = fields.boolean(u"writable"),
            .encoding = fields.string(u"encoding"),
            .unsaved = fields.boolean(u"unsaved"),
            .conflicts = listField<Conflict>(fields, u"conflicts")};
}

QJsonObject DocumentState::toJson() const {
    return {{QStringLiteral("path"), path},         {QStringLiteral("file"), file},
            {QStringLiteral("writable"), writable}, {QStringLiteral("encoding"), encoding},
            {QStringLiteral("unsaved"), unsaved},   {QStringLiteral("conflicts"), jsonList(conflicts)}};
}

} // namespace protocol
