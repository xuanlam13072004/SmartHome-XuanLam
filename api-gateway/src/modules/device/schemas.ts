import { z } from 'zod';
import { STATS_RANGES } from './stats';

const macRegex = /^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$/;
const macSchema = z.string().trim().transform(value => value.toUpperCase()).pipe(
    z.string().regex(macRegex)
);
const networkFingerprintSchema = z.string()
    .trim()
    .transform(value => value.toLowerCase())
    .pipe(z.string().regex(/^[0-9a-f]{64}$/));

export const claimSchema = z.object({
    body: z.object({
        mac: macSchema,
        secret_key: z.string().min(8).max(128),
        name: z.string().min(1).max(120).optional(),
        network_fingerprint: networkFingerprintSchema.optional(),
    }),
});

export const unpairSchema = z.object({
    params: z.object({
        mac: macSchema,
    }),
});

export const operationSchema = z.object({
    params: z.object({
        mac: macSchema,
    }),
    body: z.object({
        instance_id: z.string().regex(/^[a-z][a-z0-9_]{1,63}$/),
        operation_name: z.string().regex(/^[a-z][a-z0-9_]{1,63}$/),
        input: z.record(z.unknown()).optional(),
        idempotency_key: z.string().min(1).max(128).optional(),
        expected_state_version: z.number().int().nonnegative().optional(),
        // The door PIN for an operation that needs it (devicePin.ts); never stored.
        device_pin: z.string().regex(/^\d{1,12}$/).optional(),
    }),
});

export const resourceSessionSchema = z.object({
    params: z.object({
        mac: macSchema,
        instanceId: z.string().regex(/^[a-z][a-z0-9_]{1,63}$/),
        resourceId: z.string().regex(/^[a-z][a-z0-9_]{1,63}$/),
    }),
    // Optional operation input, validated against the Catalog operation schema
    // (for example { from, to } for recording playback).
    body: z.object({
        input: z.record(z.unknown()).optional(),
    }).strict().default({}),
});

export const operationStatusSchema = z.object({
    params: z.object({
        mac: macSchema,
        operationId: z.string().uuid(),
    }),
});

export const resourceSessionStatusSchema = z.object({
    params: z.object({
        mac: macSchema,
        sessionId: z.string().uuid(),
    }),
});

export const replaceCredentialSchema = z.object({
    params: z.object({
        mac: macSchema,
        instanceId: z.string().regex(/^[a-z][a-z0-9_]{1,63}$/),
        credentialName: z.string().regex(/^[a-z][a-z0-9_]{1,63}$/),
    }),
    body: z.object({
        material: z.string().min(1).max(4096),
        label: z.string().trim().min(1).max(120).optional(),
        idempotency_key: z.string().min(1).max(128).optional(),
    }),
});

export const credentialListSchema = z.object({
    params: z.object({ mac: macSchema }),
});

export const deviceStateSchema = z.object({
    params: z.object({
        mac: macSchema,
    }),
});

export const deviceEventsSchema = z.object({
    params: z.object({
        mac: macSchema,
    }),
    query: z.object({
        limit: z.coerce.number().int().min(1).max(200).default(50),
        cursor: z.string().min(1).max(512).optional(),
        event_name: z.string().regex(/^[a-z][a-z0-9_]{1,63}$/).optional(),
    }),
});

export const deviceStatsSchema = z.object({
    params: z.object({
        mac: macSchema,
    }),
    query: z.object({
        range: z.enum(STATS_RANGES).default('24h'),
    }),
});

export const updateDeviceSchema = z.object({
    params: z.object({
        mac: macSchema,
    }),
    body: z.object({
        name: z.string().min(1).max(120),
    }),
});
