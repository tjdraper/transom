#include "Placeholder.h"

#include "Protocol/ProtocolVersions.h"
#include "TransomCore/Rope.h"

QString Placeholder::message() const {
    const auto text =
        transom::Rope::fromText(tr("Transom is still being built.\nThere's nothing to open yet.").toStdString());
    return QString::fromStdString(text.string());
}

int Placeholder::protocolVersion() const {
    return ProtocolVersions::current().version;
}
