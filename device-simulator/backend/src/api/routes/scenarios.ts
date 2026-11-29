import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Interventions } from '../../environment/home-model';
import { getRuntimeManager } from '../../runtime/manager';
import { describeScenario, SCENARIOS } from '../../scenarios/catalog';
import { scenarioBatchOf, startScenarioBatch } from '../../scenarios/batch';
import { getDeviceContext, getOrCreateRuntime } from './devices';

/**
 * The environment of a virtual device and its test scenarios
 * (docs/architecture/simulator-models.md):
 *   GET    /api/scenarios                     the catalogue
 *   GET    /api/devices/:mac/environment      true environment + sensor readings
 *   POST   /api/devices/:mac/environment      a physical cause (leak, flame, rain…)
 *   GET    /api/devices/:mac/scenario         the running or last scenario, with its chart
 *   POST   /api/devices/:mac/scenario         start one
 *   DELETE /api/devices/:mac/scenario         stop it
 *   GET|POST|DELETE /api/simulation-runs/:id/scenario-batch   the same on many devices
 */

const normalizeMac = (value: string) => value.trim().toUpperCase();
const release = <T extends z.ZodTypeAny>(schema: T) => schema.nullable().optional();
const ramp = (minimum: number, maximum: number) => z.object({
    target: z.number().min(minimum).max(maximum),
    rate_per_min: z.number().positive().max(60),
}).strict();

/** Physical bounds: the true air may be hotter than a DHT11 can read (it saturates at 50 °C). */
const environmentActionSchema = z.discriminatedUnion('type', [
    z.object({
        type: z.literal('intervene'),
        changes: z.object({
            gas_leak_l_min: release(z.number().min(0).max(60)),
            ventilation: release(z.enum(['closed', 'exhaust'])),
            flame: release(z.boolean()),
            kitchen_temperature: release(ramp(0, 90)),
            kitchen_humidity: release(ramp(0, 100)),
            dht_fault: release(z.boolean()),
            mq2_fault: release(z.boolean()),
            soil_sensor_fault: release(z.boolean()),
            tank_sensor_fault: release(z.boolean()),
            rain: release(z.boolean()),
            wifi_rssi: release(z.number().int().min(-100).max(-20)),
        }).strict(),
    }).strict(),
    z.object({ type: z.literal('soil'), percent: z.number().min(0).max(100) }).strict(),
    z.object({ type: z.literal('tank'), percent: z.number().min(0).max(100) }).strict(),
    z.object({ type: z.literal('reboot') }).strict(),
    z.object({ type: z.literal('reset') }).strict(),
]);

type EnvironmentActionBody = z.infer<typeof environmentActionSchema>;

/** API body → model interventions; null releases; false releases a flame or a fault. */
function interventionsOf(changes: Extract<EnvironmentActionBody, { type: 'intervene' }>['changes']): Partial<Record<keyof Interventions, unknown>> {
    const out: Partial<Record<keyof Interventions, unknown>> = {};
    const flag = (value: boolean | null | undefined) => (value ? true : undefined);
    const map: Array<[keyof typeof changes, keyof Interventions, (value: never) => unknown]> = [
        ['gas_leak_l_min', 'gasLeakLitresPerMinute', (value: number | null) => (value ? value : undefined)],
        ['ventilation', 'ventilation', (value: string | null) => value ?? undefined],
        ['flame', 'flame', flag],
        ['kitchen_temperature', 'kitchenTemperature', (value: { target: number; rate_per_min: number } | null) => (
            value ? { target: value.target, ratePerMin: value.rate_per_min } : undefined)],
        ['kitchen_humidity', 'kitchenHumidity', (value: { target: number; rate_per_min: number } | null) => (
            value ? { target: value.target, ratePerMin: value.rate_per_min } : undefined)],
        ['dht_fault', 'dhtFault', flag],
        ['mq2_fault', 'mq2Fault', flag],
        ['soil_sensor_fault', 'soilSensorFault', flag],
        ['tank_sensor_fault', 'tankSensorFault', flag],
        ['rain', 'rain', (value: boolean | null) => value ?? undefined],
        ['wifi_rssi', 'wifiRssi', (value: number | null) => value ?? undefined],
    ];
    for (const [key, target, convert] of map) {
        if (key in changes) out[target] = convert(changes[key] as never);
    }
    return out;
}

const deviceRuntime = async (app: FastifyInstance, mac: string) => {
    const context = await getDeviceContext(mac);
    if (!context) return null;
    return getOrCreateRuntime(getRuntimeManager(app.log), context);
};

export default async function scenarioRoutes(app: FastifyInstance) {
    app.get('/api/scenarios', async () => ({
        success: true,
        scenarios: SCENARIOS.map(scenario => describeScenario(scenario)),
    }));

    app.get('/api/devices/:mac/environment', async (request, reply) => {
        const mac = normalizeMac((request.params as { mac: string }).mac);
        const runtime = getRuntimeManager(app.log).getDevice(mac);
        if (!runtime) return reply.status(404).send({ success: false, error: 'The virtual device is not running' });
        reply.header('Cache-Control', 'no-store');
        return {
            success: true,
            kind: runtime.environmentKind,
            environment: runtime.environmentSnapshot,
            scenario: runtime.scenarioStatus(false),
        };
    });

    app.post('/api/devices/:mac/environment', async (request, reply) => {
        const mac = normalizeMac((request.params as { mac: string }).mac);
        const parsed = environmentActionSchema.safeParse(request.body);
        if (!parsed.success) return reply.status(400).send({ success: false, error: parsed.error.flatten() });
        const runtime = await deviceRuntime(app, mac).catch(() => null);
        if (!runtime) return reply.status(404).send({ success: false, error: 'Device not found' });
        try {
            const body = parsed.data;
            const state = await runtime.applyEnvironmentAction(body.type === 'intervene'
                ? { type: 'intervene', changes: interventionsOf(body.changes) }
                : body);
            return { success: true, state, environment: runtime.environmentSnapshot };
        } catch (error) {
            return reply.status(409).send({ success: false, error: {
                code: 'ENVIRONMENT_ACTION_REJECTED', message: error instanceof Error ? error.message : 'Action failed',
            } });
        }
    });

    app.get('/api/devices/:mac/scenario', async (request, reply) => {
        const mac = normalizeMac((request.params as { mac: string }).mac);
        const runtime = getRuntimeManager(app.log).getDevice(mac);
        reply.header('Cache-Control', 'no-store');
        return { success: true, scenario: runtime?.scenarioStatus(true) ?? null };
    });

    app.post('/api/devices/:mac/scenario', async (request, reply) => {
        const mac = normalizeMac((request.params as { mac: string }).mac);
        const parsed = z.object({ scenario_id: z.string().min(1).max(64) }).strict().safeParse(request.body);
        if (!parsed.success) return reply.status(400).send({ success: false, error: parsed.error.flatten() });
        const runtime = await deviceRuntime(app, mac).catch(() => null);
        if (!runtime) return reply.status(404).send({ success: false, error: 'Device not found' });
        try {
            return { success: true, scenario: await runtime.startScenario(parsed.data.scenario_id) };
        } catch (error) {
            return reply.status(409).send({ success: false, error: {
                code: 'SCENARIO_REJECTED', message: error instanceof Error ? error.message : 'Scenario failed',
            } });
        }
    });

    app.delete('/api/devices/:mac/scenario', async (request) => {
        const mac = normalizeMac((request.params as { mac: string }).mac);
        const runtime = getRuntimeManager(app.log).getDevice(mac);
        return { success: true, scenario: runtime?.stopScenario() ?? null };
    });

    app.get('/api/simulation-runs/:id/scenario-batch', async (request, reply) => {
        const { id } = request.params as { id: string };
        reply.header('Cache-Control', 'no-store');
        return { success: true, batch: scenarioBatchOf(id)?.summary() ?? null };
    });

    app.post('/api/simulation-runs/:id/scenario-batch', async (request, reply) => {
        const { id } = request.params as { id: string };
        const parsed = z.object({
            scenario_id: z.string().min(1).max(64),
            count: z.number().int().min(1).max(2000),
            spread_seconds: z.number().int().min(0).max(3600).default(60),
        }).strict().safeParse(request.body);
        if (!parsed.success) return reply.status(400).send({ success: false, error: parsed.error.flatten() });
        try {
            const batch = startScenarioBatch(id, parsed.data.scenario_id, getRuntimeManager(app.log).runDevices(id),
                parsed.data.count, parsed.data.spread_seconds);
            return { success: true, batch: batch.summary() };
        } catch (error) {
            return reply.status(409).send({ success: false, error: {
                code: 'SCENARIO_BATCH_REJECTED', message: error instanceof Error ? error.message : 'Batch failed',
            } });
        }
    });

    app.delete('/api/simulation-runs/:id/scenario-batch', async (request) => {
        const { id } = request.params as { id: string };
        const batch = scenarioBatchOf(id);
        batch?.stop();
        return { success: true, batch: batch?.summary() ?? null };
    });
}
