#pragma once

#include "Protocol/ProtocolError.h"

#include <QByteArray>
#include <QJsonValue>
#include <QString>

#include <functional>
#include <optional>

namespace protocol {

// Any message: a request, a response, or a notification. What's left out is undefined or empty.
struct MessageEnvelope {
    std::optional<qint64> id = {};
    QString method = {};
    QJsonValue params = QJsonValue(QJsonValue::Undefined);
    QJsonValue result = QJsonValue(QJsonValue::Undefined);
    std::optional<ProtocolError> error = {};

    [[nodiscard]] bool isRefused() const { return error.has_value(); }
    [[nodiscard]] QByteArray toJson() const;
    // Nothing for a body that isn't one JSON object of valid Unicode. The connection it came on is
    // closed without an answer.
    static std::optional<MessageEnvelope> decode(const QByteArray& body);
};

// Why the conversation can't go on, when it can't. Safe to log.
using Problem = std::optional<QString>;

using AnswerHandler = std::function<Problem(const MessageEnvelope&)>;

// An answer's result, unless it's a refusal or doesn't have T's shape.
template <class T> std::optional<T> resultOf(const MessageEnvelope& envelope) {
    if (envelope.isRefused()) {
        return std::nullopt;
    }
    return decoded<T>(envelope.result);
}

// The problem with an answer that resultOf couldn't read.
Problem unreadAnswer(const MessageEnvelope& envelope);

} // namespace protocol
