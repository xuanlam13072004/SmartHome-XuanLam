import crypto from 'node:crypto';
import net from 'node:net';
import mqtt from 'mqtt';
import { env } from '../../config/env';

export interface BrokerCredentials {
    username: string;
    password: string;
}

const brokerUrl = (): string => `mqtt://${env.MQTT_HOST}:${env.MQTT_PORT}`;

/**
 * Creates the MQTT connection of one virtual device. Like a physical device it
 * authenticates with username = MAC and its own factory-issued password.
 */
export const createDeviceMqttClient = (
    clientId: string,
    credentials: BrokerCredentials,
    cleanSession: boolean = true,
): mqtt.MqttClient => mqtt.connect(brokerUrl(), {
    clientId,
    username: credentials.username,
    password: credentials.password,
    clean: cleanSession,
    // 5–30 s, different for every device: after a broker restart thousands of
    // devices come back spread over half a minute instead of all at once.
    reconnectPeriod: 5000 + Math.floor(Math.random() * 25_000),
    connectTimeout: env.MQTT_CONNECT_TIMEOUT_MS,
});

export const resolveMqttTopic = (template: string, deviceId: string): string =>
    template
        .replaceAll('{device_id}', deviceId)
        .replaceAll('{hub_id}', deviceId);

/**
 * Whether the broker's MQTT port answers (a TCP connection, no login): the
 * Simulator has no broker account of its own, only its devices have one.
 */
export const probeMqtt = (timeoutMs = 5000): Promise<void> => new Promise((resolve, reject) => {
    const socket = net.connect({ host: env.MQTT_HOST, port: env.MQTT_PORT });
    const done = (error?: Error) => {
        socket.removeAllListeners();
        socket.destroy();
        if (error) reject(error);
        else resolve();
    };
    socket.setTimeout(timeoutMs, () => done(new Error(`MQTT broker ${env.MQTT_HOST}:${env.MQTT_PORT} did not answer`)));
    socket.once('connect', () => done());
    socket.once('error', (error) => done(error));
});

/**
 * Whether the broker answers a login, not only its port. A throwaway account
 * is refused, as it should be: any CONNACK proves that the path to the broker
 * and the broker's own check of logins (EMQX → PostgreSQL) work. A port that
 * accepts the connection and never answers is what a broken path looks like
 * (a TCP check alone passes there, devices then time out by thousands).
 */
export const probeMqttLogin = (timeoutMs = 5000): Promise<void> => new Promise((resolve, reject) => {
    const where = `${env.MQTT_HOST}:${env.MQTT_PORT}`;
    const client = mqtt.connect(brokerUrl(), {
        clientId: `simulator-probe-${crypto.randomBytes(4).toString('hex')}`,
        username: 'simulator-probe',
        password: crypto.randomBytes(16).toString('hex'),
        reconnectPeriod: 0,
        connectTimeout: timeoutMs,
    });
    let settled = false;
    const done = (error?: Error) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        client.end(true);
        if (error) reject(error);
        else resolve();
    };
    const timer = setTimeout(
        () => done(new Error(`MQTT broker ${where} accepted the connection but did not answer a login within ${timeoutMs / 1000} s`)),
        timeoutMs + 500,
    );
    client.once('connect', () => done());
    // A CONNACK refusal carries its numeric code; network errors carry a string one (ECONNREFUSED…).
    client.once('error', (error) => done(
        typeof (error as { code?: unknown }).code === 'number' ? undefined
            : new Error(`MQTT broker ${where} did not answer a login: ${error.message}`),
    ));
    client.once('close', () => done(new Error(`MQTT broker ${where} closed the connection without answering the login`)));
});
