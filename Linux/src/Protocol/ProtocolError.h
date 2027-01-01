#pragma once

#include "Protocol/JsonFields.h"

#include <QJsonObject>
#include <QJsonValue>
#include <QString>

#include <cstdint>

namespace protocol {

// The codes, as §16 of the spec lists them. An answer can hold one this build doesn't know.
enum class ErrorCode : std::int64_t {
    None = 0,
    InvalidRequest = -32600,
    MethodNotFound = -32601,
    InvalidParams = -32602,
    InternalError = -32603,
    Unauthenticated = 1000,
    SignInFailed = 1001,
    RateLimited = 1002,
    PairingRefused = 1003,
    PresenceFailed = 1004,
    NeedsPerson = 1005,
    LocalOnly = 1006,
    NotListening = 1007,
    Cancelled = 1010,
    NotFound = 1011,
    AlreadyAnswered = 1012,
    NoApp = 1013,
    Unreadable = 1020,
    NotText = 1021,
    AlreadyExists = 1022,
    NoTrash = 1023,
    WriteFailed = 1024,
    IsOpen = 1025,
    IsScratch = 1026,
    OutOfDate = 1030,
    VersionGone = 1031,
    HasConflicts = 1032,
    HasUnsavedEdits = 1033,
    CannotEncode = 1034,
    BadPattern = 1040,
};

// The code's name in the spec, or empty for one this build doesn't know.
QString errorName(ErrorCode code);

// A refusal or a failure. The message is safe to log, and the data may not be.
struct ProtocolError {
    ErrorCode code{};
    QString message;
    QJsonValue data = QJsonValue(QJsonValue::Undefined);

    static ProtocolError read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
};

} // namespace protocol
