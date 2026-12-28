#pragma once

#include "Protocol/JsonFields.h"
#include "Protocol/ProtocolVersions.h"

#include <QJsonObject>
#include <QString>
#include <QStringList>

#include <optional>

// Connecting, signing in, and pairing.
namespace protocol {

struct ClientInfo {
    QString kind;
    QString version;
    QString platform;

    [[nodiscard]] QJsonObject toJson() const;
};

// What a runner says of itself once a connection has signed in.
struct RunnerInfo {
    QString name;
    QString version;
    QString platform;

    static RunnerInfo read(JsonFields& fields);
};

struct Hello {
    ProtocolVersions protocol;
    QStringList features;
    ClientInfo client;
    bool interactive = false;

    [[nodiscard]] QJsonObject toJson() const;
};

// Has a nonce to sign in with, or the runner when there's no need to.
struct HelloResult {
    ProtocolVersions protocol;
    bool signedIn = false;
    QString nonce;
    std::optional<RunnerInfo> runner;

    static HelloResult read(JsonFields& fields);
};

struct SignIn {
    QString deviceId;
    QString signature;

    [[nodiscard]] QJsonObject toJson() const;
};

struct SignInResult {
    RunnerInfo runner;

    static SignInResult read(JsonFields& fields);
};

struct NewDevice {
    QString name;
    QString kind;
    QString platform;

    [[nodiscard]] QJsonObject toJson() const;
};

struct Pair {
    QString token;
    NewDevice device;
    QString publicKey;

    [[nodiscard]] QJsonObject toJson() const;
};

struct PairResult {
    QString deviceId;

    static PairResult read(JsonFields& fields);
};

} // namespace protocol
