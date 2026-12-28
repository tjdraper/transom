#pragma once

#include "Protocol/JsonFields.h"
#include "TransomCore/Positions.h"
#include "TransomCore/Rope.h"

#include <QByteArray>
#include <QJsonObject>

#include <optional>
#include <vector>

namespace protocol {

// Replaces the bytes from start up to end with UTF-8 text.
struct Change {
    transom::ByteOffset start;
    transom::ByteOffset end;
    QByteArray text;

    static Change read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
    friend bool operator==(const Change&, const Change&) = default;
};

using Changes = std::vector<Change>;

// False inside a code point.
bool isBoundary(const transom::Rope& text, transom::ByteOffset offset);

// Makes changes to text. All of them count in the text before any is made. Nothing when they don't
// fit it.
std::optional<transom::Rope> applied(const transom::Rope& text, const Changes& changes);

// Joins two lists of changes into one that does the same, where next counts in the text that first
// makes.
Changes composed(Changes first, const Changes& next);

} // namespace protocol
