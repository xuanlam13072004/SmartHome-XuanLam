import type Redis from 'ioredis';
// @ts-ignore - shared CommonJS constants
import { CACHE_PREFIXES } from '../../../../shared/constants';

/**
 * The local network a device reported before it was claimed (MQTT Worker
 * keeps it from the device's presence; docs/architecture/README.md,
 * "Hub–Node"). An opaque sha256, never the Wi-Fi name.
 */
const NETWORK_FINGERPRINT = /^[0-9a-f]{64}$/;

type Log = { warn: (obj: unknown, message?: string) => void };

/** The fingerprint [mac] reported, or undefined (none, expired, unreadable). */
export async function readReportedNetwork(redis: Redis, mac: string, log: Log) {
    try {
        const value = await redis.get(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`);
        return value && NETWORK_FINGERPRINT.test(value) ? value : undefined;
    } catch (error) {
        log.warn({ error, mac }, 'Could not read the network the device reported');
        return undefined;
    }
}

/** An unpaired device forgets where it was: its next owner's claim waits for a new report. */
export async function forgetReportedNetwork(redis: Redis, mac: string, log: Log) {
    try {
        await redis.del(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`);
    } catch (error) {
        log.warn({ error, mac }, 'Could not forget the network the device reported');
    }
}
