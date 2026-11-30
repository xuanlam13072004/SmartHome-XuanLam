import './setup-env';
import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import argon2 from 'argon2';
import type { FastifyInstance } from 'fastify';
import { MongoClient } from 'mongodb';
import deviceRoutes from '../src/modules/device/routes';
import { TopologyCoordinator } from '../src/workers/topologyCoordinator';
// @ts-ignore - shared CommonJS constants
import { CACHE_PREFIXES } from '../../shared/constants';
import { createTestDatabase, skipWithoutMongo, TEST_MONGO_URL, TestDatabase } from './helpers/testDatabase';
import { buildTestApp, signUp, SignedInUser } from './helpers/testApp';

/**
 * Hub–Node grouping (docs/architecture/README.md): devices of one owner on
 * one local network share a network, whether claimed by the simulator with a
 * fingerprint or from a QR label in the app; a camera never joins.
 */
let db: TestDatabase;
let app: FastifyInstance;
let mongo: MongoClient;
let coordinator: TopologyCoordinator;

const HOME = 'a'.repeat(64);
const FARM = 'b'.repeat(64);
const quiet = { debug() {}, info() {}, warn() {}, error() {} };
let counter = 0;

/** A device fresh from the factory: its record and the secret on its QR label. */
async function manufactured(productId: string) {
    counter += 1;
    const mac = `AA:BB:CC:30:${String(Math.floor(counter / 256)).padStart(2, '0')}:${(counter % 256).toString(16).toUpperCase().padStart(2, '0')}`;
    const secret = crypto.randomBytes(16).toString('hex');
    const revision = app.catalog.getProduct(productId)!.catalog_revision;
    await db.pool.query(
        `INSERT INTO factory_devices
            (mac, secret_key_hash, credential_public_key_pem, product_id, catalog_revision, firmware_family)
         VALUES ($1, $2, 'pem', $3, $4, 'test_family')`,
        [mac, await argon2.hash(secret, { memoryCost: 4096, timeCost: 2, parallelism: 1 }), productId, revision],
    );
    return { mac, secret };
}

/** What MQTT Worker keeps when a device not claimed yet reports its local network. */
const reports = (mac: string, fingerprint: string) =>
    app.redis.set(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`, fingerprint);

async function claim(owner: SignedInUser, device: { mac: string; secret: string }, extra: object = {}) {
    const response = await app.inject({
        method: 'POST', url: '/devices/claim', headers: owner.headers,
        payload: { mac: device.mac, secret_key: device.secret, ...extra },
    });
    assert.equal(response.statusCode, 200, response.body);
    return response.json().device;
}

async function membership(mac: string) {
    const result = await db.pool.query(
        `SELECT device.network_id, device.join_rank::int AS join_rank,
                network.network_fingerprint, network.topology_state,
                network.topology_epoch::int AS topology_epoch,
                (network.active_hub_device_id = device.id) AS is_hub
         FROM device_metadata AS device
         JOIN device_networks AS network ON network.id = device.network_id
         WHERE device.mac = $1`,
        [mac],
    );
    return result.rows[0];
}

const network = async (id: string) => (await db.pool.query(
    `SELECT topology_state, active_hub_device_id, topology_epoch::int AS topology_epoch
     FROM device_networks WHERE id = $1`,
    [id],
)).rows[0];

const events = async (networkId: string) => (await db.pool.query(
    `SELECT event_type, payload FROM topology_outbox WHERE network_id = $1 ORDER BY id`,
    [networkId],
)).rows;

test.describe('Hub–Node grouping', { skip: skipWithoutMongo }, () => {
    test.before(async () => {
        db = await createTestDatabase();
        mongo = await new MongoClient(TEST_MONGO_URL).connect();
        app = await buildTestApp(db.pool, [deviceRoutes], { client: mongo, db: mongo.db(`hub_node_${Date.now()}`) });
        coordinator = new TopologyCoordinator(db.pool, app.redis, quiet, app.catalog);
    });
    test.after(async () => {
        await app?.mongo.db.dropDatabase().catch(() => undefined);
        await app?.close();
        await mongo?.close();
        await db?.drop();
    });

    test('devices scanned from QR labels on one local network form one network; a camera stays alone', async () => {
        const owner = await signUp(app);
        const door = await manufactured('prod_entrance_controller');
        const hazard = await manufactured('prod_hazard_mitigation');
        const roof = await manufactured('prod_roof_controller');
        const camera = await manufactured('prod_security_camera');
        for (const device of [door, hazard, roof, camera]) await reports(device.mac, HOME);

        const first = await claim(owner, door);
        assert.equal(first.topology_role, 'hub');
        assert.equal(first.topology_state, 'stable');
        const second = await claim(owner, hazard);
        const third = await claim(owner, roof);
        assert.equal(second.topology_role, 'node');
        assert.equal(third.topology_role, 'node');
        assert.equal(second.active_hub_mac, door.mac);

        const [a, b, c] = await Promise.all([door, hazard, roof].map(device => membership(device.mac)));
        assert.equal(a.network_id, b.network_id);
        assert.equal(b.network_id, c.network_id);
        assert.deepEqual([a.join_rank, b.join_rank, c.join_rank], [1, 2, 3]);
        assert.equal(a.network_fingerprint, HOME);

        await claim(owner, camera);
        const alone = await membership(camera.mac);
        assert.notEqual(alone.network_id, a.network_id, 'a camera never joins a Hub–Node network');
        assert.notEqual(alone.network_fingerprint, HOME);
        assert.equal(alone.is_hub, true);

        // The topology event carries the fingerprint for the caches (MQTT Worker compares reports with it).
        const [claimed] = (await events(a.network_id)).slice(-1);
        assert.equal(claimed.payload.network_fingerprint, HOME);
    });

    test("another owner's device on the same kind of network is never grouped with this owner's", async () => {
        const [one, two] = [await signUp(app), await signUp(app)];
        const mine = await manufactured('prod_irrigation_manager');
        const theirs = await manufactured('prod_irrigation_manager');
        await reports(mine.mac, HOME);
        await reports(theirs.mac, HOME);
        await claim(one, mine);
        await claim(two, theirs);
        assert.notEqual((await membership(mine.mac)).network_id, (await membership(theirs.mac)).network_id);
    });

    test("the device's own report wins over the fingerprint a client sends", async () => {
        const owner = await signUp(app);
        const device = await manufactured('prod_roof_controller');
        await reports(device.mac, FARM);
        await claim(owner, device, { network_fingerprint: HOME });
        assert.equal((await membership(device.mac)).network_fingerprint, FARM);
        const sent = await manufactured('prod_roof_controller');
        await claim(owner, sent, { network_fingerprint: HOME });
        assert.equal((await membership(sent.mac)).network_fingerprint, HOME, 'without a report the client value is used');
    });

    test('a device claimed before it reported moves into the network when it does', async () => {
        const owner = await signUp(app);
        const hub = await manufactured('prod_hazard_mitigation');
        const late = await manufactured('prod_hazard_mitigation');
        await reports(hub.mac, HOME);
        await claim(owner, hub);
        await claim(owner, late);
        const isolated = await membership(late.mac);
        assert.equal(isolated.is_hub, true, 'alone until it reports');
        const home = await membership(hub.mac);
        assert.notEqual(isolated.network_id, home.network_id);

        await coordinator.handleNetworkReport(JSON.stringify({ mac: late.mac, network_fingerprint: HOME }));
        const moved = await membership(late.mac);
        assert.equal(moved.network_id, home.network_id);
        assert.equal(moved.is_hub, false);
        assert.equal(moved.join_rank, 2);
        assert.equal(moved.topology_epoch, home.topology_epoch + 1);

        const left = await network(isolated.network_id);
        assert.equal(left.topology_state, 'empty');
        assert.equal(left.active_hub_device_id, null);
        const [leftEvent] = (await events(isolated.network_id)).slice(-1);
        assert.equal(leftEvent.event_type, 'network_empty');
        assert.equal(leftEvent.payload.change.type, 'move', 'a move, not an unpair: the device keeps its owner');
        const [joinedEvent] = (await events(home.network_id)).slice(-1);
        assert.equal(joinedEvent.event_type, 'membership_changed');
        assert.equal(joinedEvent.payload.reason, 'device_moved_in');
        assert.deepEqual(joinedEvent.payload.members.map((member: any) => [member.mac, member.role]),
            [[hub.mac, 'hub'], [late.mac, 'node']]);

        const outboxBefore = (await db.pool.query('SELECT count(*)::int AS n FROM topology_outbox')).rows[0].n;
        await coordinator.handleNetworkReport(JSON.stringify({ mac: late.mac, network_fingerprint: HOME }));
        assert.equal((await db.pool.query('SELECT count(*)::int AS n FROM topology_outbox')).rows[0].n, outboxBefore,
            'a repeated report changes nothing');
    });

    test('a Hub taken to another house hands its network to the next member', async () => {
        const owner = await signUp(app);
        const hub = await manufactured('prod_roof_controller');
        const node = await manufactured('prod_irrigation_manager');
        for (const device of [hub, node]) await reports(device.mac, HOME);
        await claim(owner, hub);
        await claim(owner, node);
        const before = await membership(hub.mac);

        await coordinator.handleNetworkReport(JSON.stringify({ mac: hub.mac, network_fingerprint: FARM }));
        const farm = await membership(hub.mac);
        assert.equal(farm.network_fingerprint, FARM);
        assert.equal(farm.is_hub, true);
        assert.equal(farm.topology_state, 'stable');
        const stayed = await membership(node.mac);
        assert.equal(stayed.network_id, before.network_id);
        assert.equal(stayed.is_hub, true, 'the next member is elected');
        assert.equal(stayed.topology_state, 'electing');
        const [handover] = (await events(before.network_id)).slice(-1);
        assert.equal(handover.payload.reason, 'hub_moved_away');
        assert.equal(handover.payload.change.hub_changed, true);
    });

    test('reports that must not move anything are ignored', async () => {
        const owner = await signUp(app);
        const camera = await manufactured('prod_security_camera');
        await claim(owner, camera);
        const before = await membership(camera.mac);
        await coordinator.handleNetworkReport(JSON.stringify({ mac: camera.mac, network_fingerprint: HOME }));
        assert.equal((await membership(camera.mac)).network_id, before.network_id, 'a camera stays alone');
        await coordinator.handleNetworkReport(JSON.stringify({ mac: 'AA:BB:CC:FF:FF:01', network_fingerprint: HOME }));
        await coordinator.handleNetworkReport(JSON.stringify({ mac: camera.mac, network_fingerprint: 'not-a-hash' }));
        await coordinator.handleNetworkReport('not json');
    });

    test('an unpaired device forgets where it was', async () => {
        const owner = await signUp(app);
        const device = await manufactured('prod_hazard_mitigation');
        await reports(device.mac, HOME);
        await claim(owner, device);
        const unpaired = await app.inject({ method: 'DELETE', url: `/devices/${device.mac}`, headers: owner.headers });
        assert.equal(unpaired.statusCode, 200, unpaired.body);
        assert.equal(await app.redis.get(`${CACHE_PREFIXES.REPORTED_NETWORK}${device.mac}`), null);
    });
});
