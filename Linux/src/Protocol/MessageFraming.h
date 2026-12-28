#pragma once

#include <QByteArray>

#include <optional>

namespace protocol {

// The most a message holds on a local or signed-in connection, and on one that hasn't signed in.
inline constexpr qsizetype kMaxMessageSize = qsizetype{16} * 1024 * 1024;
inline constexpr qsizetype kMaxUnauthenticatedMessageSize = qsizetype{64} * 1024;

// The message with its length in front, or nothing for one the other side would refuse.
std::optional<QByteArray> framed(const QByteArray& body);

// Takes bytes as they arrive, and gives the whole messages in them.
class FrameReader {
public:
    explicit FrameReader(qsizetype limit) : limit_(limit) {}

    // Holds for every length read from now on.
    void setLimit(qsizetype limit) { limit_ = limit; }
    void append(const QByteArray& bytes);
    // Nothing until a whole message has arrived, or once one is refused.
    std::optional<QByteArray> next();
    // A length of zero or over the limit. The connection has to be closed.
    [[nodiscard]] bool isRefused() const { return isRefused_; }

private:
    qsizetype limit_;
    QByteArray buffer_;
    bool isRefused_ = false;
};

} // namespace protocol
