#include "Protocol/StrictJson.h"

#include <QJsonParseError>

namespace protocol {

namespace {

constexpr QByteArrayView kByteOrderMark("\xEF\xBB\xBF");

bool isDigit(char byte) {
    return byte >= '0' && byte <= '9';
}

qsizetype digitsEnd(QByteArrayView body, qsizetype start) {
    while (start < body.size() && isDigit(body[start])) {
        ++start;
    }
    return start;
}

bool isNumber(QByteArrayView token) {
    qsizetype position = token.startsWith('-') ? 1 : 0;
    const qsizetype whole = digitsEnd(token, position);
    if (whole == position || (token[position] == '0' && whole > position + 1)) {
        return false;
    }
    position = whole;
    if (position < token.size() && token[position] == '.') {
        const qsizetype fraction = digitsEnd(token, position + 1);
        if (fraction == position + 1) {
            return false;
        }
        position = fraction;
    }
    if (position < token.size() && (token[position] == 'e' || token[position] == 'E')) {
        ++position;
        if (position < token.size() && (token[position] == '+' || token[position] == '-')) {
            ++position;
        }
        const qsizetype exponent = digitsEnd(token, position);
        if (exponent == position) {
            return false;
        }
        position = exponent;
    }
    return position == token.size();
}

std::optional<int> hexUnit(QByteArrayView digits) {
    if (digits.size() != 4) {
        return std::nullopt;
    }
    int unit = 0;
    for (const char digit : digits) {
        unit *= 16;
        if (isDigit(digit)) {
            unit += digit - '0';
        } else if (digit >= 'a' && digit <= 'f') {
            unit += digit - 'a' + 10;
        } else if (digit >= 'A' && digit <= 'F') {
            unit += digit - 'A' + 10;
        } else {
            return std::nullopt;
        }
    }
    return unit;
}

// Walks the strings and numbers of a body, and writes it out again for QJsonDocument.
class Checker {
public:
    explicit Checker(QByteArrayView body) : body_(body) { checked_.reserve(body.size()); }

    std::optional<QByteArray> checked() {
        while (position_ < body_.size()) {
            const char byte = body_[position_];
            bool isGood = true;
            if (byte == '"') {
                isGood = readString();
            } else if (byte == '-' || isDigit(byte)) {
                isGood = readNumber();
            } else {
                copy(1);
            }
            if (!isGood) {
                return std::nullopt;
            }
        }
        return checked_;
    }

private:
    void copy(qsizetype count) {
        checked_.append(body_.sliced(position_, count));
        position_ += count;
    }

    bool readNumber() {
        qsizetype end = position_;
        while (end < body_.size() && QByteArrayView("+-.eE0123456789").contains(body_[end])) {
            ++end;
        }
        if (!isNumber(body_.sliced(position_, end - position_))) {
            return false;
        }
        copy(end - position_);
        return true;
    }

    bool readString() {
        copy(1);
        bool wantsLow = false;
        while (position_ < body_.size()) {
            const char byte = body_[position_];
            if (byte == '\\') {
                if (!readEscape(wantsLow)) {
                    return false;
                }
                continue;
            }
            if (wantsLow || static_cast<unsigned char>(byte) < 0x20U) {
                return false;
            }
            if (byte == '"') {
                copy(1);
                return true;
            }
            // Written as an escape, or Qt drops one that starts a string.
            if (body_.sliced(position_).startsWith(kByteOrderMark)) {
                checked_.append("\\ufeff");
                position_ += kByteOrderMark.size();
                continue;
            }
            copy(1);
        }
        return false;
    }

    bool readEscape(bool& wantsLow) {
        if (position_ + 1 >= body_.size()) {
            return false;
        }
        const char kind = body_[position_ + 1];
        if (kind != 'u') {
            if (wantsLow || !QByteArrayView("\"\\/bfnrt").contains(kind)) {
                return false;
            }
            copy(2);
            return true;
        }
        if (position_ + 6 > body_.size()) {
            return false;
        }
        const std::optional<int> unit = hexUnit(body_.sliced(position_ + 2, 4));
        if (!unit) {
            return false;
        }
        const bool isLow = *unit >= 0xDC00 && *unit <= 0xDFFF;
        if (isLow != wantsLow) {
            return false;
        }
        wantsLow = *unit >= 0xD800 && *unit <= 0xDBFF;
        copy(6);
        return true;
    }

    QByteArrayView body_;
    QByteArray checked_;
    qsizetype position_ = 0;
};

} // namespace

std::optional<QJsonDocument> parseStrictJson(const QByteArray& body) {
    if (!body.isValidUtf8()) {
        return std::nullopt;
    }
    const std::optional<QByteArray> checked = Checker(body).checked();
    if (!checked) {
        return std::nullopt;
    }
    QJsonParseError error;
    QJsonDocument document = QJsonDocument::fromJson(*checked, &error);
    if (error.error != QJsonParseError::NoError) {
        return std::nullopt;
    }
    return document;
}

QString stringFromUtf8(QByteArrayView bytes) {
    qsizetype marks = 0;
    while (bytes.startsWith(kByteOrderMark)) {
        bytes = bytes.sliced(kByteOrderMark.size());
        ++marks;
    }
    return QString(marks, QChar(0xFEFF)) + QString::fromUtf8(bytes);
}

} // namespace protocol
