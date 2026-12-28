#include "Protocol/ConnectionMessages.h"

#include <QJsonArray>

namespace protocol {

namespace {

struct Versions {
    ProtocolVersions versions;

    static Versions read(JsonFields& fields) {
        fields.require({u"version", u"oldest"});
        return {.versions = {.version = static_cast<int>(fields.integer(u"version")),
                             .oldest = static_cast<int>(fields.integer(u"oldest"))}};
    }
};

} // namespace

QJsonObject ClientInfo::toJson() const {
    return {
        {QStringLiteral("kind"), kind}, {QStringLiteral("version"), version}, {QStringLiteral("platform"), platform}};
}

RunnerInfo RunnerInfo::read(JsonFields& fields) {
    fields.require({u"name", u"version", u"platform"});
    return {
        .name = fields.string(u"name"), .version = fields.string(u"version"), .platform = fields.string(u"platform")};
}

QJsonObject Hello::toJson() const {
    const QJsonObject versions{{QStringLiteral("version"), protocol.version},
                               {QStringLiteral("oldest"), protocol.oldest}};
    return {{QStringLiteral("protocol"), versions},
            {QStringLiteral("features"), QJsonArray::fromStringList(features)},
            {QStringLiteral("client"), client.toJson()},
            {QStringLiteral("interactive"), interactive}};
}

HelloResult HelloResult::read(JsonFields& fields) {
    fields.require({u"protocol", u"signedIn"});
    if (!fields.value(u"signedIn").toBool()) {
        fields.require({u"nonce"});
    }
    return {.protocol = field<Versions>(fields, u"protocol").versions,
            .signedIn = fields.boolean(u"signedIn"),
            .nonce = fields.string(u"nonce"),
            .runner = optionalField<RunnerInfo>(fields, u"runner")};
}

QJsonObject SignIn::toJson() const {
    return {{QStringLiteral("deviceId"), deviceId}, {QStringLiteral("signature"), signature}};
}

SignInResult SignInResult::read(JsonFields& fields) {
    fields.require({u"runner"});
    return {.runner = field<RunnerInfo>(fields, u"runner")};
}

QJsonObject NewDevice::toJson() const {
    return {{QStringLiteral("name"), name}, {QStringLiteral("kind"), kind}, {QStringLiteral("platform"), platform}};
}

QJsonObject Pair::toJson() const {
    return {{QStringLiteral("token"), token},
            {QStringLiteral("device"), device.toJson()},
            {QStringLiteral("publicKey"), publicKey}};
}

PairResult PairResult::read(JsonFields& fields) {
    fields.require({u"deviceId"});
    return {.deviceId = fields.string(u"deviceId")};
}

} // namespace protocol
