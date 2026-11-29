import assert from 'node:assert/strict';
import net from 'node:net';
import test from 'node:test';

/**
 * The Simulator's MQTT check asks for a login answer, not an open port
 * (infrastructure/mqtt/client.ts). Two fake brokers: one refuses the login,
 * one accepts the connection and never answers.
 */
const fakeBroker = (onConnection: (socket: net.Socket) => void) => new Promise<net.Server>((resolve) => {
    const server = net.createServer(onConnection);
    server.listen(0, '127.0.0.1', () => resolve(server));
});

const useBroker = async (server: net.Server) => {
    const { port } = server.address() as net.AddressInfo;
    process.env.MQTT_HOST = '127.0.0.1';
    process.env.MQTT_PORT = String(port);
    const { env } = await import('../src/config/env');
    Object.assign(env, { MQTT_HOST: '127.0.0.1', MQTT_PORT: port });
    return import('../src/infrastructure/mqtt/client');
};

test('a broker that refuses the throwaway login answers the check', async () => {
    // CONNACK, MQTT 3.1.1: return code 5 = not authorized.
    const server = await fakeBroker(socket => socket.once('data', () => socket.write(Buffer.from([0x20, 0x02, 0x00, 0x05]))));
    try {
        const { probeMqttLogin } = await useBroker(server);
        await probeMqttLogin(2000);
    } finally {
        server.close();
    }
});

test('a port that accepts the connection and never answers fails the check', async () => {
    const sockets: net.Socket[] = [];
    const server = await fakeBroker(socket => { sockets.push(socket); });
    try {
        const { probeMqttLogin } = await useBroker(server);
        await assert.rejects(probeMqttLogin(500), /did not answer a login/);
    } finally {
        for (const socket of sockets) socket.destroy();
        server.close();
    }
});
