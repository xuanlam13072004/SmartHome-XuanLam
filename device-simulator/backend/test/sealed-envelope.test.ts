import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import test from 'node:test';
import { openSealedEnvelope, pinFromAccessProof } from '../src/runtime/sealed-envelope';

const keys = crypto.generateKeyPairSync('rsa', {
    modulusLength: 2048,
    publicKeyEncoding: { type: 'spki', format: 'pem' },
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
});

/** Sealed as the Gateway does (api-gateway/src/modules/device/devicePin.ts). */
function seal(payload: object, publicKey = keys.publicKey) {
    const key = crypto.randomBytes(32);
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
    const ciphertext = Buffer.concat([cipher.update(JSON.stringify(payload), 'utf8'), cipher.final()]);
    return {
        algorithm: 'RSA-OAEP-256+A256GCM',
        encrypted_key_base64: crypto.publicEncrypt(
            { key: publicKey, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: 'sha256' }, key,
        ).toString('base64'),
        iv_base64: iv.toString('base64'),
        ciphertext_base64: ciphertext.toString('base64'),
        auth_tag_base64: cipher.getAuthTag().toString('base64'),
    };
}

const operation = {
    operation_id: '6f1c2d1e-1111-4a5b-8c9d-0123456789ab',
    device_id: 'AA:BB:CC:00:11:22',
    instance_id: 'main_lock',
    operation_name: 'unlock',
};

test('the door reads the PIN sealed for this one operation', () => {
    const proof = seal({ purpose: 'operation_pin', ...operation, device_id: operation.device_id.toLowerCase(), pin: '135790' });
    assert.equal(pinFromAccessProof(openSealedEnvelope(keys.privateKey, proof), operation), '135790');
});

test('a proof for another operation, device or action opens nothing', () => {
    const content = { purpose: 'operation_pin', ...operation, pin: '135790' };
    for (const other of [
        { operation_id: '00000000-0000-4000-8000-000000000000' },
        { device_id: 'AA:BB:CC:00:11:23' },
        { operation_name: 'lock' },
        { instance_id: 'lcd' },
        { purpose: 'credential' },
        { pin: 135790 },
    ]) {
        assert.equal(pinFromAccessProof({ ...content, ...other }, operation), null, JSON.stringify(other));
    }
});

test('a tampered or foreign envelope cannot be opened', () => {
    const proof = seal({ purpose: 'operation_pin', ...operation, pin: '135790' });
    const flipped = Buffer.from(proof.ciphertext_base64, 'base64');
    flipped[0] ^= 1;
    assert.throws(() => openSealedEnvelope(keys.privateKey, { ...proof, ciphertext_base64: flipped.toString('base64') }));
    const other = crypto.generateKeyPairSync('rsa', { modulusLength: 2048, publicKeyEncoding: { type: 'spki', format: 'pem' }, privateKeyEncoding: { type: 'pkcs8', format: 'pem' } });
    assert.throws(() => openSealedEnvelope(keys.privateKey, seal({ pin: '1' }, other.publicKey)));
    assert.throws(() => openSealedEnvelope(keys.privateKey, { ...proof, algorithm: 'none' }), /invalid/);
    assert.throws(() => openSealedEnvelope(keys.privateKey, null), /invalid/);
});
