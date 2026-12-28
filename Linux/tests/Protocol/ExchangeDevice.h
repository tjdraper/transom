#pragma once

#include "Protocol/ExchangeNames.h"
#include "Protocol/RunnerSession.h"
#include "Protocol/StrictJson.h"

#include <QJsonObject>
#include <QString>

#include <map>
#include <memory>

// Why a step failed, if it did.
using Failure = std::optional<QString>;

// A device in an exchange, with its session and the IDs its requests have in the fixture.
class ExchangeDevice {
public:
    ExchangeDevice(const QString& name, const QJsonObject& connection, ExchangeNames& names);

    Failure take(const QJsonObject& step);
    // What's typed is held until the next step from the client, so there can be something to send.
    Failure expectNothing();

private:
    Failure expect(const QJsonObject& message);
    Failure ask(const QString& method, const QJsonObject& params);
    Failure receive(const QJsonObject& message);
    Failure shows(const QJsonObject& want);
    Failure relaunch();
    std::shared_ptr<protocol::OpenDocument> document(const QJsonValue& id);

    ExchangeNames& names_;
    protocol::SessionOptions options_;
    std::unique_ptr<protocol::RunnerSession> session_;
    std::map<qint64, qint64> ids_;
    bool isHeld_ = false;
};
