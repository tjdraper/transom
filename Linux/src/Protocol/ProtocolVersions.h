#pragma once

#include <cstdint>

// Whether an app and a runner can work together, or which one has to be updated.
enum class ProtocolAgreement : std::uint8_t { Compatible, UpdateApp, UpdateRunner };

// The protocol version a program speaks, and the oldest it still understands.
struct ProtocolVersions {
    int version = 0;
    int oldest = 0;

    // What this build speaks.
    static ProtocolVersions current();
    static ProtocolAgreement agreement(const ProtocolVersions& app, const ProtocolVersions& runner);
    friend bool operator==(const ProtocolVersions&, const ProtocolVersions&) = default;
};
