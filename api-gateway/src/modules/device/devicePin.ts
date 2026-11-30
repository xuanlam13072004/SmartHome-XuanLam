import crypto from 'node:crypto';

/**
 * Opening a door from afar needs the door PIN (docs/architecture/door-pin.md).
 *
 * The PIN is checked by the device firmware, never by the Gateway: the
 * catalog says the PIN credential is verified by the device and is
 * write-only, so the Gateway keeps no copy of it. What the user types is
 * sealed for the device (RSA-OAEP-256 + AES-256-GCM, the envelope of
 * credential jobs), bound to the one operation it opens, and travels in the
 * operation context as `access_proof` (a key without "pin": the database
 * refuses any outbox payload with a key named like a secret). The device
 * checks it with the keypad's own attempt counter and lockout, so typing in
 * the app is no easier to guess than typing at the door.
 *
 * Which operations: a guarded catalog operation (below) of a Product that
 * has a PIN credential verified by the device firmware.
 */
const PIN_GUARDED: ReadonlyArray<{ capability_id: string; operation: string }> = [
    { capability_id: 'door_lock', operation: 'unlock' },
];

export const PIN_PROOF_ALGORITHM = 'RSA-OAEP-256+A256GCM';
export const PIN_PROOF_PURPOSE = 'operation_pin';

export interface DevicePinRequirement {
    /** The instance holding the PIN credential ("pin_auth"). */
    instance_id: string;
    credential: string;
    /** Exact number of digits. */
    length: number;
}

type CatalogProduct = { credentials?: Record<string, any>; capability_instances?: any[] } | null | undefined;
type CatalogOperation = { id?: string; capability_id?: string } | null | undefined;

/** The PIN [operation] needs, or null when it needs none. */
export function devicePinRequirement(product: CatalogProduct, operation: CatalogOperation): DevicePinRequirement | null {
    if (!product || !operation) return null;
    const guarded = PIN_GUARDED.some(item => item.capability_id === operation.capability_id && item.operation === operation.id);
    if (!guarded) return null;
    const credential = Object.values(product.credentials ?? {}).find((item: any) => (
        item?.kind === 'pin' && item?.verification_authority === 'device_firmware'
    )) as any;
    if (!credential) return null;
    const constraints = credential.constraints ?? {};
    return {
        instance_id: String(credential.instance_id),
        credential: String(credential.id),
        length: Number(constraints.max_length ?? constraints.min_length ?? 6),
    };
}

/** Whether [pin] has the shape the requirement asks for (digits, exact length). */
export function devicePinFormatValid(requirement: DevicePinRequirement, pin: string): boolean {
    return pin.length === requirement.length && /^\d+$/.test(pin);
}

/**
 * The product as the app reads it (GET /products): each guarded operation
 * carries `device_pin` so the app asks for the PIN instead of a bare
 * confirmation. The catalog itself is unchanged.
 */
export function withDevicePinHints<T extends Record<string, any>>(product: T): T {
    const hinted = (operation: any) => {
        const requirement = devicePinRequirement(product, operation);
        return requirement ? { ...operation, device_pin: requirement } : operation;
    };
    const instances = (product.capability_instances ?? []).map((instance: any) => ({
        ...instance,
        operations: (instance.operations ?? []).map((operation: any) => (
            hinted({ ...operation, capability_id: instance.capability_id })
        )).map(({ capability_id: _, ...operation }: any) => operation),
    }));
    const operations = Object.fromEntries(Object.entries(product.operations ?? {})
        .map(([key, operation]) => [key, hinted(operation)]));
    return { ...product, capability_instances: instances, operations };
}

export interface SealedEnvelope {
    algorithm: typeof PIN_PROOF_ALGORITHM;
    encrypted_key_base64: string;
    iv_base64: string;
    ciphertext_base64: string;
    auth_tag_base64: string;
}

/** [payload] as JSON, readable only with the device's credential private key. */
export function sealForDevice(publicKeyPem: string, payload: Record<string, unknown>): SealedEnvelope {
    const key = crypto.randomBytes(32);
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
    const plaintext = Buffer.from(JSON.stringify(payload), 'utf8');
    const ciphertext = Buffer.concat([cipher.update(plaintext), cipher.final()]);
    plaintext.fill(0);
    const encryptedKey = crypto.publicEncrypt(
        { key: publicKeyPem, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: 'sha256' },
        key,
    );
    key.fill(0);
    return {
        algorithm: PIN_PROOF_ALGORITHM,
        encrypted_key_base64: encryptedKey.toString('base64'),
        iv_base64: iv.toString('base64'),
        ciphertext_base64: ciphertext.toString('base64'),
        auth_tag_base64: cipher.getAuthTag().toString('base64'),
    };
}

/** The PIN typed for one operation, sealed for the device that runs it. */
export function sealPinProof(publicKeyPem: string, binding: {
    operation_id: string;
    device_id: string;
    instance_id: string;
    operation_name: string;
    pin: string;
}): SealedEnvelope {
    return sealForDevice(publicKeyPem, { purpose: PIN_PROOF_PURPOSE, ...binding });
}
