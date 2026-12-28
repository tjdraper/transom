#pragma once

#include "Protocol/DocumentState.h"
#include "Protocol/TextChanges.h"
#include "TransomCore/Rope.h"

#include <QByteArray>
#include <QJsonObject>
#include <QString>

#include <optional>
#include <vector>

namespace protocol {

// A text that the client and the runner both have.
struct SharedText {
    QString documentId;
    TextVersion version{};
    transom::Rope text;
    DocumentState state;

    static SharedText read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
};

// An edit that was sent, and hasn't been answered.
struct WaitingEdit {
    QString editId;
    Changes changes;

    static WaitingEdit read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
};

// A document with something typed that the runner hasn't answered.
struct KeptDocument {
    QString path;
    SharedText shared;
    std::optional<WaitingEdit> waiting;
    Changes typed;

    // The text on screen, or nothing when the edits don't fit the shared text.
    [[nodiscard]] std::optional<transom::Rope> text() const;
    static KeptDocument read(JsonFields& fields);
    [[nodiscard]] QJsonObject toJson() const;
};

QByteArray keptToJson(const std::vector<KeptDocument>& kept);

// Nothing when it's damaged.
std::optional<std::vector<KeptDocument>> keptFromJson(const QByteArray& body);

} // namespace protocol
