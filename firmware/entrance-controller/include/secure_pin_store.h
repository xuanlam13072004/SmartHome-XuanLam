#pragma once

#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include <array>
#include <cstdint>

enum class CredentialApplyResult : std::uint8_t {
    Applied,
    InvalidEnvelope,
    PrivateKeyUnavailable,
    DecryptionFailed,
    ContractMismatch,
    InvalidPin,
    StorageFailed,
};

/**
 * The PIN sent with a remote unlock, sealed by the Gateway for this device
 * and bound to one operation (context.access_proof, docs/architecture/door-pin.md).
 */
enum class AccessProofResult : std::uint8_t {
    Missing,
    Matches,
    Mismatch,
    Invalid,
    NotConfigured,
};

class SecurePinStore {
public:
    bool begin();
    bool configured() const;
    bool verify(const char* candidate);
    bool replace(const char* sixDigitPin);

    CredentialApplyResult applyEncryptedEnvelope(
        JsonObjectConst envelope,
        const char* expectedJobId,
        const char* expectedInstanceId,
        const char* expectedCredentialName
    );

    /** Opens the proof, checks it was made for this operation and compares the PIN; the PIN is wiped. */
    AccessProofResult verifyAccessProof(
        JsonObjectConst proof,
        const char* expectedOperationId,
        const char* expectedDeviceId,
        const char* expectedInstanceId,
        const char* expectedOperationName
    );

    static const char* resultReason(CredentialApplyResult result);

private:
    static constexpr std::size_t SaltBytes = 16;
    static constexpr std::size_t DigestBytes = 32;

    Preferences preferences_;
    bool ready_ = false;
    bool configured_ = false;

    bool loadVerifier(
        std::array<std::uint8_t, SaltBytes>& salt,
        std::array<std::uint8_t, DigestBytes>& digest
    );
};
