#include "Protocol/MessageFraming.h"

#include <QtEndian>

namespace protocol {

namespace {
constexpr qsizetype kLengthSize = 4;
} // namespace

std::optional<QByteArray> framed(const QByteArray& body) {
    if (body.isEmpty() || body.size() > kMaxMessageSize) {
        return std::nullopt;
    }
    QByteArray message(kLengthSize, '\0');
    qToBigEndian(static_cast<quint32>(body.size()), message.data());
    message.append(body);
    return message;
}

void FrameReader::append(const QByteArray& bytes) {
    if (!isRefused_) {
        buffer_.append(bytes);
    }
}

std::optional<QByteArray> FrameReader::next() {
    if (isRefused_ || buffer_.size() < kLengthSize) {
        return std::nullopt;
    }
    const auto size = static_cast<qsizetype>(qFromBigEndian<quint32>(buffer_.constData()));
    // Before the body arrives, so a stranger can't make this hold much.
    if (size == 0 || size > limit_) {
        isRefused_ = true;
        buffer_.clear();
        return std::nullopt;
    }
    if (buffer_.size() - kLengthSize < size) {
        return std::nullopt;
    }
    QByteArray body = buffer_.mid(kLengthSize, size);
    buffer_.remove(0, kLengthSize + size);
    return body;
}

} // namespace protocol
