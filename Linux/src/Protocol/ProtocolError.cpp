#include "Protocol/ProtocolError.h"

namespace protocol {

QString errorName(ErrorCode code) {
    switch (code) {
    case ErrorCode::None:
        break;
    case ErrorCode::InvalidRequest:
        return QStringLiteral("invalidRequest");
    case ErrorCode::MethodNotFound:
        return QStringLiteral("methodNotFound");
    case ErrorCode::InvalidParams:
        return QStringLiteral("invalidParams");
    case ErrorCode::InternalError:
        return QStringLiteral("internalError");
    case ErrorCode::Unauthenticated:
        return QStringLiteral("unauthenticated");
    case ErrorCode::SignInFailed:
        return QStringLiteral("signInFailed");
    case ErrorCode::RateLimited:
        return QStringLiteral("rateLimited");
    case ErrorCode::PairingRefused:
        return QStringLiteral("pairingRefused");
    case ErrorCode::PresenceFailed:
        return QStringLiteral("presenceFailed");
    case ErrorCode::NeedsPerson:
        return QStringLiteral("needsPerson");
    case ErrorCode::LocalOnly:
        return QStringLiteral("localOnly");
    case ErrorCode::NotListening:
        return QStringLiteral("notListening");
    case ErrorCode::Cancelled:
        return QStringLiteral("cancelled");
    case ErrorCode::NotFound:
        return QStringLiteral("notFound");
    case ErrorCode::AlreadyAnswered:
        return QStringLiteral("alreadyAnswered");
    case ErrorCode::NoApp:
        return QStringLiteral("noApp");
    case ErrorCode::Unreadable:
        return QStringLiteral("unreadable");
    case ErrorCode::NotText:
        return QStringLiteral("notText");
    case ErrorCode::AlreadyExists:
        return QStringLiteral("alreadyExists");
    case ErrorCode::NoTrash:
        return QStringLiteral("noTrash");
    case ErrorCode::WriteFailed:
        return QStringLiteral("writeFailed");
    case ErrorCode::IsOpen:
        return QStringLiteral("isOpen");
    case ErrorCode::IsScratch:
        return QStringLiteral("isScratch");
    case ErrorCode::OutOfDate:
        return QStringLiteral("outOfDate");
    case ErrorCode::VersionGone:
        return QStringLiteral("versionGone");
    case ErrorCode::HasConflicts:
        return QStringLiteral("hasConflicts");
    case ErrorCode::HasUnsavedEdits:
        return QStringLiteral("hasUnsavedEdits");
    case ErrorCode::CannotEncode:
        return QStringLiteral("cannotEncode");
    case ErrorCode::BadPattern:
        return QStringLiteral("badPattern");
    }
    return {};
}

ProtocolError ProtocolError::read(JsonFields& fields) {
    fields.require({u"code", u"message"});
    return {.code = static_cast<ErrorCode>(fields.integer(u"code")),
            .message = fields.string(u"message"),
            .data = fields.value(u"data")};
}

QJsonObject ProtocolError::toJson() const {
    QJsonObject object{{QStringLiteral("code"), static_cast<qint64>(code)}, {QStringLiteral("message"), message}};
    if (!data.isUndefined()) {
        object.insert(QStringLiteral("data"), data);
    }
    return object;
}

} // namespace protocol
