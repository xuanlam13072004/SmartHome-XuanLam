import './setup-env';
import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { MongoClient } from 'mongodb';
import deviceRoutes from '../src/modules/device/routes';
import sceneRoutes from '../src/modules/scenes/routes';
import { devicePinRequirement, withDevicePinHints } from '../src/modules/device/devicePin';
import { createTestDatabase, skipWithoutMongo, TEST_MONGO_URL, TestDatabase } from './helpers/testDatabase';
import { buildTestApp, signUp, SignedInUser } from './helpers/testApp';
import { createOwnedDevice } from './helpers/fixtures';

/**
 * Opening a door from afar needs the door PIN (devicePin.ts): the Gateway
 * seals it for the door and never keeps it; the door checks it.
 */
let db: TestDatabase;
let app: FastifyInstance;
let mongo: MongoClient;

const keys = crypto.generateKeyPairSync('rsa', {
    modulusLength: 2048,
    publicKeyEncoding: { type: 'spki', format: 'pem' },
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
});

function openSealed(envelope: any): any {
    const key = crypto.privateDecrypt(
        { key: keys.privateKey, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: 'sha256' },
        Buffer.from(envelope.encrypted_key_base64, 'base64'),
    );
    const decipher = crypto.createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.iv_base64, 'base64'));
    decipher.setAuthTag(Buffer.from(envelope.auth_tag_base64, 'base64'));
    return JSON.parse(Buffer.concat([
        decipher.update(Buffer.from(envelope.ciphertext_base64, 'base64')), decipher.final(),
    ]).toString('utf8'));
}

const operate = (user: SignedInUser, mac: string, body: object) => app.inject({
    method: 'POST', url: `/devices/${mac}/operations`, headers: user.headers, payload: body,
});

test('only a door unlock of a Product with a device-checked PIN needs the PIN', () => {
    const product = {
        credentials: {
            'pin_auth.pin': {
                id: 'pin', instance_id: 'pin_auth', kind: 'pin', verification_authority: 'device_firmware',
                constraints: { min_length: 6, max_length: 6 },
            },
        },
    };
    assert.deepEqual(devicePinRequirement(product, { id: 'unlock', capability_id: 'door_lock' }),
        { instance_id: 'pin_auth', credential: 'pin', length: 6 });
    assert.equal(devicePinRequirement(product, { id: 'lock', capability_id: 'door_lock' }), null);
    assert.equal(devicePinRequirement(product, { id: 'open', capability_id: 'cover_controller' }), null);
    assert.equal(devicePinRequirement({ credentials: {} }, { id: 'unlock', capability_id: 'door_lock' }), null,
        'a door without a PIN credential is confirmed as the catalog says');
});

test.describe('door PIN', { skip: skipWithoutMongo }, () => {
    test.before(async () => {
        db = await createTestDatabase();
        mongo = await new MongoClient(TEST_MONGO_URL).connect();
        app = await buildTestApp(db.pool, [deviceRoutes, sceneRoutes], { client: mongo, db: mongo.db(`door_pin_${Date.now()}`) });
    });
    test.after(async () => {
        await app?.mongo.db.dropDatabase().catch(() => undefined);
        await app?.close();
        await mongo?.close();
        await db?.drop();
    });

    test('the products the app reads mark the operations that need the PIN', async () => {
        const products = (await app.inject({ method: 'GET', url: '/products' })).json().products;
        const entrance = products.find((product: any) => product.product_id === 'prod_entrance_controller');
        const lock = entrance.capability_instances.find((instance: any) => instance.instance_id === 'main_lock');
        const byId = Object.fromEntries(lock.operations.map((operation: any) => [operation.id, operation]));
        assert.deepEqual(byId.unlock.device_pin, { instance_id: 'pin_auth', credential: 'pin', length: 6 });
        assert.equal(byId.unlock.confirmation, 'confirm', 'the catalog itself is unchanged');
        assert.equal(byId.lock.device_pin, undefined);
        assert.equal(byId.unlock.capability_id, undefined, 'the instance view keeps its shape');
        assert.deepEqual(entrance.operations['main_lock.unlock'].device_pin, byId.unlock.device_pin);
        const single = (await app.inject({ method: 'GET', url: '/products/prod_entrance_controller' })).json().product;
        assert.deepEqual(single.operations['main_lock.unlock'].device_pin, byId.unlock.device_pin);
        const others = products.filter((product: any) => product.product_id !== 'prod_entrance_controller');
        assert.ok(others.every((product: any) => Object.values(product.operations).every((operation: any) => !operation.device_pin)));
        // The shared compiled catalog is not changed by the view.
        assert.equal((app.catalog.getOperation('prod_entrance_controller', 'main_lock', 'unlock') as any).device_pin, undefined);
        assert.equal(withDevicePinHints({ operations: {}, capability_instances: [] }).capability_instances.length, 0);
    });

    test('unlocking sends the PIN sealed for the door and this operation only', async () => {
        const owner = await signUp(app);
        const door = await createOwnedDevice(db.pool, owner.id, {
            name: 'Cửa chính', productId: 'prod_entrance_controller', catalogRevision: 6, publicKeyPem: keys.publicKey,
        });
        const unlock = { instance_id: 'main_lock', operation_name: 'unlock' };

        const missing = await operate(owner, door.mac, unlock);
        assert.equal(missing.statusCode, 403);
        assert.equal(missing.json().error.code, 'DEVICE_PIN_REQUIRED');
        for (const pin of ['12345', '1234567', '12345a']) {
            const bad = await operate(owner, door.mac, { ...unlock, device_pin: pin });
            assert.equal(bad.statusCode, 400, pin);
        }

        const sent = await operate(owner, door.mac, { ...unlock, device_pin: '135790' });
        assert.equal(sent.statusCode, 200, sent.body);
        const operationId = sent.json().operation_id;
        const outbox = (await db.pool.query('SELECT payload FROM operation_outbox WHERE operation_id = $1', [operationId])).rows[0].payload;
        assert.deepEqual(openSealed(outbox.context.access_proof), {
            purpose: 'operation_pin', operation_id: operationId, device_id: door.mac,
            instance_id: 'main_lock', operation_name: 'unlock', pin: '135790',
        });
        assert.equal(outbox.context.access_proof.algorithm, 'RSA-OAEP-256+A256GCM');
        assert.ok(!JSON.stringify(outbox).includes('135790'), 'the PIN is never in clear');
        const stored = await db.pool.query('SELECT input FROM device_operations WHERE id = $1', [operationId]);
        assert.deepEqual(stored.rows[0].input, {});

        // Locking needs no PIN; a PIN sent along is not forwarded.
        const locked = await operate(owner, door.mac, { instance_id: 'main_lock', operation_name: 'lock', device_pin: '135790' });
        assert.equal(locked.statusCode, 200, locked.body);
        const lockOutbox = (await db.pool.query('SELECT payload FROM operation_outbox WHERE operation_id = $1', [locked.json().operation_id])).rows[0].payload;
        assert.deepEqual(lockOutbox.context, {});
    });

    test('a door whose key cannot seal refuses instead of sending the PIN unprotected', async () => {
        const owner = await signUp(app);
        const door = await createOwnedDevice(db.pool, owner.id, { productId: 'prod_entrance_controller', catalogRevision: 6 });
        const refused = await operate(owner, door.mac, { instance_id: 'main_lock', operation_name: 'unlock', device_pin: '135790' });
        assert.equal(refused.statusCode, 409);
        assert.equal(refused.json().error.code, 'CREDENTIAL_KEY_UNAVAILABLE');
        assert.equal((await db.pool.query('SELECT count(*)::int AS n FROM device_operations WHERE device_id = $1', [door.id])).rows[0].n, 0);
    });
});
