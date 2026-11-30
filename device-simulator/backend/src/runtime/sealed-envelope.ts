import crypto from 'node:crypto';

/**
 * What the Gateway seals for one device (RSA-OAEP-256 + AES-256-GCM): new
 * credentials (credential jobs) and the PIN sent with a remote unlock (the
 * operation's access proof, docs/architecture/door-pin.md). Only the device's
 * factory credential key opens it.
 */
export const SEALED_ALGORITHM = 'RSA-OAEP-256+A256GCM';

export function openSealedEnvelope(privateKeyPem: string, input: unknown): Record<string, unknown> {
    const envelope = input as Record<string, unknown> | null;
    if (
        !envelope
        || typeof envelope !== 'object'
        || envelope.algorithm !== SEALED_ALGORITHM
        || typeof envelope.encrypted_key_base64 !== 'string'
        || typeof envelope.iv_base64 !== 'string'
        || typeof envelope.ciphertext_base64 !== 'string'
        || typeof envelope.auth_tag_base64 !== 'string'
    ) {
        throw new Error('Sealed envelope is invalid');
    }
    const key = crypto.privateDecrypt(
        { key: privateKeyPem, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: 'sha256' },
        Buffer.from(envelope.encrypted_key_base64, 'base64'),
    );
    const decipher = crypto.createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.iv_base64, 'base64'));
    decipher.setAuthTag(Buffer.from(envelope.auth_tag_base64, 'base64'));
    const plaintext = Buffer.concat([
        decipher.update(Buffer.from(envelope.ciphertext_base64, 'base64')),
        decipher.final(),
    ]);
    key.fill(0);
    const content = JSON.parse(plaintext.toString('utf8')) as unknown;
    plaintext.fill(0);
    if (!content || typeof content !== 'object' || Array.isArray(content)) throw new Error('Sealed content is invalid');
    return content as Record<string, unknown>;
}

/**
 * The PIN in an opened access proof, or null when the proof was made for
 * another operation, device or action (a proof is good for one operation).
 */
export function pinFromAccessProof(
    content: Record<string, unknown>,
    expected: { operation_id: string; device_id: string; instance_id: string; operation_name: string },
): string | null {
    const matches = content.purpose === 'operation_pin'
        && content.operation_id === expected.operation_id
        && String(content.device_id ?? '').toUpperCase() === expected.device_id.toUpperCase()
        && content.instance_id === expected.instance_id
        && content.operation_name === expected.operation_name
        && typeof content.pin === 'string';
    return matches ? content.pin as string : null;
}
