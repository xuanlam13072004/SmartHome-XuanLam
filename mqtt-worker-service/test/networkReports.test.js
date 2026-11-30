'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
    REPORTED_NETWORK_TTL_SECONDS,
    rememberReportedNetwork,
    reportedNetworkFingerprint,
    requestNetworkMove,
} = require('../src/services/networkReports');
const { handleStatusMessage } = require('../src/workers/telemetrySubscriber');
const { CACHE_PREFIXES, REDIS_CHANNELS } = require('../../shared/constants');

class FakeRedis {
    constructor() {
        this.values = new Map();
        this.ttls = new Map();
        this.published = [];
    }
    async get(key) { return this.values.get(key) ?? null; }
    async set(key, value, ...args) {
        if (args.includes('NX') && this.values.has(key)) return null;
        this.values.set(key, String(value));
        const ex = args.indexOf('EX');
        if (ex >= 0) this.ttls.set(key, Number(args[ex + 1]));
        return 'OK';
    }
    async publish(channel, message) {
        this.published.push({ channel, payload: JSON.parse(message) });
        return 1;
    }
}

const mac = '02:30:00:00:00:01';
const home = 'a'.repeat(64);
const otherHome = 'b'.repeat(64);
const logger = { info() {}, warn() {}, debug() {}, error() {} };

test('only a well-formed fingerprint counts', () => {
    assert.equal(reportedNetworkFingerprint({ network_fingerprint: ` ${home.toUpperCase()} ` }), home);
    assert.equal(reportedNetworkFingerprint({ network_fingerprint: 'abc' }), null);
    assert.equal(reportedNetworkFingerprint({ network_fingerprint: 42 }), null);
    assert.equal(reportedNetworkFingerprint({}), null);
});

test('a report before the claim is kept for the claim, a week at most', async () => {
    const redis = new FakeRedis();
    await rememberReportedNetwork(redis, mac, home);
    assert.equal(await redis.get(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`), home);
    assert.equal(redis.ttls.get(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`), REPORTED_NETWORK_TTL_SECONDS);
});

test('a claimed device on another network asks the Gateway once to move it', async () => {
    const redis = new FakeRedis();
    const transport = { network_id: 'net-1', network_fingerprint: otherHome };

    assert.equal(await requestNetworkMove(redis, mac, home, transport), true);
    assert.deepEqual(redis.published.map(item => item.channel), [REDIS_CHANNELS.DEVICE_NETWORK_REPORTED]);
    assert.deepEqual(
        { ...redis.published[0].payload, reported_at: undefined },
        { mac, network_fingerprint: home, network_id: 'net-1', reported_at: undefined },
    );
    assert.equal(await requestNetworkMove(redis, mac, home, transport), false, 'heartbeats do not repeat it');
    assert.equal(redis.published.length, 1);
});

test('no request when the device is already grouped there or the cache does not say', async () => {
    const redis = new FakeRedis();
    assert.equal(await requestNetworkMove(redis, mac, home, { network_id: 'n', network_fingerprint: home }), false);
    assert.equal(await requestNetworkMove(redis, mac, home, { network_id: 'n', network_fingerprint: null }), false);
    assert.equal(redis.published.length, 0);
});

test('presence without an assignment: the network is remembered, nothing else happens', async () => {
    const redis = new FakeRedis();
    const presence = (body, origin = mac) => handleStatusMessage(
        `smarthome/${origin}/status`,
        Buffer.from(JSON.stringify({ schema: 'device.presence.v2', device_id: mac, ...body })),
        { redis },
        {},
        logger,
    );

    await presence({ status: 'online', network_fingerprint: home });
    assert.equal(await redis.get(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`), home);

    await presence({ status: 'heartbeat', network_fingerprint: otherHome }, '02:30:00:00:00:99');
    assert.equal(await redis.get(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`), home,
        'only the device itself says where it is');
    await presence({ status: 'offline', network_fingerprint: otherHome });
    assert.equal(await redis.get(`${CACHE_PREFIXES.REPORTED_NETWORK}${mac}`), home,
        'an offline message (last will) is no report');
    assert.equal(redis.published.length, 0, 'no online state for a device without an owner');
});
