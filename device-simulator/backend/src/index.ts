import crypto from 'node:crypto';
import cors from '@fastify/cors';
import fastify, {
    type FastifyBaseLogger,
    type FastifyInstance,
} from 'fastify';
import { env } from './config/env';
import {
    closeMongo,
    initMongo,
    pingMongo,
} from './infrastructure/mongodb/client';
import { probeMqttLogin } from './infrastructure/mqtt/client';
import { stopConnectScheduler } from './runtime/connect-scheduler';
import { apiGateway } from './infrastructure/api-gateway/client';
import { loadCatalog, getCachedCatalog } from './catalog/loader';
import { createRunsRoutes } from './api/routes/runs';
import { createUsersRoutes } from './api/routes/users';
import devicesRoutes from './api/routes/devices';
import cameraRoutes from './api/routes/camera';
import { configureMediaLogger, getMediaStore } from './media';
import eventsRoutes from './api/routes/events';
import streamRoutes from './api/routes/stream';
import catalogRoutes from './api/routes/catalog';
import factoryRoutes from './api/routes/factory';
import overviewRoutes from './api/routes/overview';
import probeRoutes from './api/routes/probes';
import scenarioRoutes from './api/routes/scenarios';
import { getFactoryService } from './factory/service';
import { CleanupCronjob } from './cleanup/cronjob';
import { RecoveryService } from './recovery/service';
import { getGenerationQueue } from './generation/queue';
import { getRuntimeManager } from './runtime/manager';
import { getRunMetricsService } from './metrics/service';
import { getTelemetryScheduler } from './runtime/telemetry-scheduler';
import { getRegistryWriter } from './runtime/registry-writer';
import { flushSimulatorEvents } from './events/service';
import { stopPresenceHeartbeatScheduler } from './runtime/presence-heartbeat-scheduler';
import { retryStartupDependency } from './startup/retry';

interface PreflightCheck {
    status: 'ok' | 'error';
    latency_ms: number;
    message?: string;
}

const safeTokenEquals = (received: string | undefined, expected: string): boolean => {
    if (!received) return false;
    const receivedBuffer = Buffer.from(received);
    const expectedBuffer = Buffer.from(expected);
    return receivedBuffer.length === expectedBuffer.length
        && crypto.timingSafeEqual(receivedBuffer, expectedBuffer);
};

const runCheck = async (operation: () => Promise<unknown>): Promise<PreflightCheck> => {
    const startedAt = performance.now();
    try {
        await operation();
        return {
            status: 'ok',
            latency_ms: Math.round(performance.now() - startedAt),
        };
    } catch (error) {
        return {
            status: 'error',
            latency_ms: Math.round(performance.now() - startedAt),
            message: error instanceof Error ? error.message : String(error),
        };
    }
};

const startDependency = <T>(
    name: string,
    operation: () => Promise<T>,
    logger: FastifyBaseLogger,
): Promise<T> => retryStartupDependency(name, operation, {
    attempts: env.STARTUP_RETRY_ATTEMPTS,
    delayMs: env.STARTUP_RETRY_DELAY_MS,
    onRetry: ({ attempt, attempts, delayMs, error }) => {
        logger.warn(
            {
                err: error,
                dependency: name,
                attempt,
                attempts,
                retry_in_ms: delayMs,
            },
            'Simulator dependency is unavailable; retrying startup',
        );
    },
});

export const buildApp = async (): Promise<{
    app: FastifyInstance;
    cleanupJob: CleanupCronjob;
}> => {
    if (!env.SIMULATOR_ENABLED) {
        throw new Error('Device Simulator is disabled. Set SIMULATOR_ENABLED=true to start it.');
    }

    const app = fastify({
        logger: {
            level: env.NODE_ENV === 'development' ? 'debug' : 'info',
            redact: {
                paths: [
                    'req.headers.authorization',
                    'authorization',
                    '*.password',
                    '*.secret',
                    '*.secret_key',
                    '*.credential',
                    '*.access_token',
                    '*.refresh_token',
                ],
                censor: '[REDACTED]',
            },
            transport: env.NODE_ENV === 'development'
                ? { target: 'pino-pretty', options: { colorize: true } }
                : undefined,
        },
    });

    const allowedOrigins = new Set(
        env.ADMIN_CORS_ORIGINS.split(',').map((origin) => origin.trim()).filter(Boolean),
    );
    await app.register(cors, {
        origin: (origin, callback) => {
            if (!origin || allowedOrigins.has(origin)) callback(null, true);
            else callback(new Error('Origin is not allowed by simulator CORS policy'), false);
        },
        methods: ['GET', 'POST', 'PATCH', 'OPTIONS'],
        allowedHeaders: ['Content-Type', 'Authorization'],
    });

    app.addHook('onRequest', async (request, reply) => {
        if (request.method === 'OPTIONS' || request.url.startsWith('/api/health')) return;
        const header = request.headers.authorization;
        const token = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
        if (!safeTokenEquals(token, env.ADMIN_TOKEN)) {
            return reply.status(401).send({
                success: false,
                error: { code: 'UNAUTHORIZED', message: 'Invalid simulator admin token' },
            });
        }
    });

    app.setErrorHandler((error, _request, reply) => {
        const typedError = error as Error & { statusCode?: number };
        const statusCode = Number(typedError.statusCode) || 500;
        if (statusCode >= 500) app.log.error({ err: error }, 'Unhandled simulator request error');
        else app.log.warn({ err: error }, 'Simulator request rejected');
        return reply.status(statusCode).send({
            success: false,
            error: {
                code: statusCode >= 500 ? 'INTERNAL_ERROR' : 'REQUEST_ERROR',
                message: statusCode >= 500 ? 'Internal simulator error' : typedError.message,
            },
        });
    });

    app.get('/api/health', async () => ({
        status: 'ok',
        service: 'device-simulator',
        enabled: env.SIMULATOR_ENABLED,
        timestamp: new Date().toISOString(),
    }));

    app.get('/api/preflight', async (_request, reply) => {
        const checks = {
            api_gateway: await runCheck(() => apiGateway.health()),
            // The factory key is right (a status read of a MAC nobody uses).
            factory_api: await runCheck(() => apiGateway.factoryDeviceStatus(['02:00:00:00:00:00'])),
            mongodb: await runCheck(() => pingMongo()),
            // A real login answer (refused, as it should be), not only an open port.
            mqtt: await runCheck(() => probeMqttLogin()),
            catalog: await runCheck(async () => {
                if (getCachedCatalog().length === 0) throw new Error('Product catalog is empty');
            }),
        };
        const ready = Object.values(checks).every((check) => check.status === 'ok');
        return reply.status(ready ? 200 : 503).send({
            success: ready,
            enabled: env.SIMULATOR_ENABLED,
            environment: env.NODE_ENV,
            checks,
        });
    });

    await startDependency('MongoDB', () => initMongo(app.log), app.log);
    await startDependency('API Gateway Product Catalog', loadCatalog, app.log);
    app.log.info({ productCount: getCachedCatalog().length }, 'Product catalog loaded');
    configureMediaLogger((message, data) => app.log.info(data || {}, message));
    await startDependency('Virtual camera storage', () => getMediaStore().init(), app.log);
    const runtimeManager = getRuntimeManager(app.log);
    await startDependency('MQTT broker', () => runtimeManager.start(), app.log);
    await probeMqttLogin().catch((error) => app.log.warn(
        { err: error },
        'The MQTT broker does not answer logins; virtual devices keep retrying until it does',
    ));
    // Registers the claim/unpair listener before any device runtime starts.
    getFactoryService(app.log);
    const metricsService = getRunMetricsService(app.log);
    metricsService.start();

    const cleanupJob = new CleanupCronjob(app.log);
    await app.register(createRunsRoutes(cleanupJob));
    await app.register(createUsersRoutes(cleanupJob));
    await app.register(devicesRoutes);
    await app.register(cameraRoutes);
    await app.register(eventsRoutes);
    await app.register(streamRoutes);
    await app.register(catalogRoutes);
    await app.register(factoryRoutes);
    await app.register(overviewRoutes);
    await app.register(probeRoutes);
    await app.register(scenarioRoutes);

    app.addHook('onClose', async () => {
        await cleanupJob.stop();
        await getGenerationQueue(app.log).stopAll();
        await runtimeManager.disconnectAll();
        stopConnectScheduler();
        await getRegistryWriter().stop();
        await flushSimulatorEvents();
        getTelemetryScheduler().stop();
        stopPresenceHeartbeatScheduler();
        await metricsService.stop();
        await closeMongo();
    });

    return { app, cleanupJob };
};

export const start = async (): Promise<void> => {
    const { app, cleanupJob } = await buildApp();
    await app.listen({ port: env.PORT, host: env.HOST });
    app.log.info({ host: env.HOST, port: env.PORT }, 'Device Simulator backend listening');
    await cleanupJob.recoverInterruptedCleanups();
    await new RecoveryService(app.log).recover();
    await getFactoryService(app.log).recover();
    cleanupJob.start();
    const shutdown = () => {
        void app.close().catch(error => {
            app.log.error({ err: error }, 'Simulator shutdown failed');
            process.exitCode = 1;
        });
    };
    process.once('SIGTERM', shutdown);
    process.once('SIGINT', shutdown);
};

if (require.main === module) {
    start().catch(async (error) => {
        console.error('Device Simulator failed to start:', error);
        await closeMongo().catch(() => undefined);
        process.exit(1);
    });
}
