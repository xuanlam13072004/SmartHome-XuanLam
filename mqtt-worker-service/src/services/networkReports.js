'use strict';

/**
 * Hub–Node grouping by the local network a device reports
 * (docs/architecture/README.md, "Hub–Node").
 *
 * A device with a Hub–Node radio puts `network_fingerprint` (an opaque
 * sha256, never the Wi-Fi name itself) in its presence. Devices of one owner
 * on the same local network form one Hub–Node network:
 *
 * - before it is claimed (no assignment, so no transport) the report is kept
 *   for a while; the claim reads it and puts the device straight into the
 *   owner's network for that fingerprint;
 * - once claimed, a report that differs from the network it is grouped in
 *   asks the Gateway to move it (claimed before it was switched on, or moved
 *   to another house). One request per device at a time.
 */

const { CACHE_PREFIXES, REDIS_CHANNELS } = require('../../../shared/constants');

const NETWORK_FINGERPRINT = /^[0-9a-f]{64}$/;
// Long enough for a device to wait on a shelf before its owner scans it.
const REPORTED_NETWORK_TTL_SECONDS = 7 * 24 * 60 * 60;
// The Gateway applies a move in well under a second; asking again later
// covers a Gateway that missed the message.
const MOVE_REQUEST_INTERVAL_SECONDS = 30;

/** The fingerprint in a presence message, or null when absent or malformed. */
function reportedNetworkFingerprint(status) {
    if (typeof status?.network_fingerprint !== 'string') return null;
    const value = status.network_fingerprint.trim().toLowerCase();
    return NETWORK_FINGERPRINT.test(value) ? value : null;
}

/** Keeps the network a device not claimed yet is on, for its claim. */
async function rememberReportedNetwork(redis, mac, fingerprint) {
    await redis.set(
        `${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`,
        fingerprint,
        'EX',
        REPORTED_NETWORK_TTL_SECONDS,
    );
}

/**
 * A claimed device reported [fingerprint]; [transport] is its validated
 * topology (with the fingerprint of the network it is in). Asks the Gateway
 * to move it when the two differ. Returns true when a request was sent.
 */
async function requestNetworkMove(redis, mac, fingerprint, transport) {
    const current = transport?.network_fingerprint;
    // Unknown until the Gateway has rebuilt the topology cache: wait for it.
    if (!current || current === fingerprint) return false;
    const first = await redis.set(
        `${CACHE_PREFIXES.NETWORK_RECONCILE_THROTTLE}${mac}`,
        '1',
        'EX',
        MOVE_REQUEST_INTERVAL_SECONDS,
        'NX',
    );
    if (first !== 'OK') return false;
    await redis.publish(REDIS_CHANNELS.DEVICE_NETWORK_REPORTED, JSON.stringify({
        mac,
        network_fingerprint: fingerprint,
        network_id: transport.network_id,
        reported_at: new Date().toISOString(),
    }));
    return true;
}

module.exports = {
    MOVE_REQUEST_INTERVAL_SECONDS,
    REPORTED_NETWORK_TTL_SECONDS,
    rememberReportedNetwork,
    reportedNetworkFingerprint,
    requestNetworkMove,
};
