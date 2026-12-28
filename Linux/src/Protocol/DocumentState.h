#pragma once

#include "Protocol/JsonFields.h"
#include "TransomCore/Positions.h"

#include <QByteArray>
#include <QJsonObject>
#include <QString>

#include <cstdint>
#include <optional>
#include <vector>

namespace protocol {

// Numbers a document's texts. Within one document ID, a version always means the same text.
enum class TextVersion : std::int64_t {};

TextVersion versionField(JsonFields& fields, QStringView key);

// A text that can also be null, or left out, which mean different things.
struct SentText {
    bool isSent = false;
    // Nothing when it was sent as null.
    std::optional<QByteArray> text;

    static SentText read(const JsonFields& object, QStringView key, JsonFields& owner);
    void write(QJsonObject& object, const QString& key) const;
};

// Where a change or a conflict's other text came from.
struct Source {
    QString kind;
    QString name;

    static Source read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
};

// Lines that two sides changed differently. The document holds one side's text, from start up to
// end, and other is the other side's.
struct Conflict {
    QString conflictId;
    transom::ByteOffset start;
    transom::ByteOffset end;
    SentText other;
    Source from;

    static Conflict read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
};

// Everything about a document but its text.
struct DocumentState {
    QString path = {};
    QString file = {};
    bool writable = false;
    QString encoding = {};
    bool unsaved = false;
    std::vector<Conflict> conflicts = {};

    static DocumentState read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
};

} // namespace protocol
