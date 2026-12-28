#include "Protocol/ProtocolVersions.h"

ProtocolVersions ProtocolVersions::current() {
    return {.version = 1, .oldest = 1};
}

ProtocolAgreement ProtocolVersions::agreement(const ProtocolVersions& app, const ProtocolVersions& runner) {
    if (app.version < runner.oldest) {
        return ProtocolAgreement::UpdateApp;
    }
    if (runner.version < app.oldest) {
        return ProtocolAgreement::UpdateRunner;
    }
    return ProtocolAgreement::Compatible;
}
