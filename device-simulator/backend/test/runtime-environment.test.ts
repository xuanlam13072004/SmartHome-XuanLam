import assert from 'node:assert/strict';
import test from 'node:test';
import { generateInitialState } from '../src/generation/telemetry-generator';
import { DeviceRuntime } from '../src/runtime/device-runtime';
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { compileCatalog, loadCatalogV2 } = require('../../../shared/catalog-v2');

const products = compileCatalog(loadCatalogV2()).product_index as Record<string, any>;
const flush = async () => {
    for (let index = 0; index < 5; index += 1) await new Promise(resolve => setImmediate(resolve));
};

/** An offline runtime with the registry and MQTT stubbed out (timers mocked by each test). */
function offlineRuntime(productId: string) {
    const product = products[productId];
    const logger = { child: () => logger, info() {}, warn() {}, error() {}, debug() {} } as any;
    const transport = { isRelayAvailable: () => false, onBrokerUnavailable() {} } as any;
    const runtime = new DeviceRuntime('test-run', 'AA:00:00:00:00:1A', product, 15000, 0, 0, 0, logger, transport, generateInitialState(product));
    const events: Array<{ event_name: string; data: Record<string, unknown> }> = [];
    (runtime as any).persistRegistryState = async () => undefined;
    (runtime as any).updateRuntimeState = async () => undefined;
    // The device's events, still reported to a running scenario like the real method does.
    (runtime as any).emitDeviceEvent = async (event: any) => {
        events.push(event);
        (runtime as any).scenario?.onEvent(event.event_name, event.data, `test:${events.length}`);
    };
    return { runtime, events };
}

test('a running hazard runtime: the MQ-2 warms up, a hose leak raises the alarm through the sensor loop', async t => {
    const start = Date.parse('2026-11-29T20:00:00+07:00');
    t.mock.timers.enable({ apis: ['setTimeout', 'Date'], now: start });
    const { runtime, events } = offlineRuntime('prod_hazard_mitigation');
    t.after(async () => { await runtime.dispose(); t.mock.timers.reset(); });
    const reported = (instance: string, property: string) => (runtime as any).state.instances[instance].reported[property];

    assert.equal(reported('kitchen_gas', 'calibration_state'), 'warming_up');
    assert.equal(reported('hazard', 'risk_level'), 'sensor_fault');
    for (let second = 0; second < 32; second += 2) { t.mock.timers.tick(2000); await flush(); }
    assert.equal(reported('kitchen_gas', 'calibration_state'), 'ready');
    assert.equal(reported('hazard', 'risk_level'), 'normal');

    await assert.rejects(runtime.patchState({ instances: { kitchen_temperature: { reported: { temperature: 125 } } } }), /virtual sensor/);

    const summary = await runtime.startScenario('gas_hose_detached');
    assert.equal(summary.status, 'running');
    await flush();
    for (let second = 0; second < 150; second += 2) { t.mock.timers.tick(2000); await flush(); }
    assert.equal(reported('hazard', 'risk_level'), 'alarm');
    assert.equal(reported('hazard', 'incident_state'), 'active');
    assert.equal(reported('alarm_siren', 'audible_state'), 'sounding');
    assert.ok(Number(reported('kitchen_gas', 'gas_level')) >= 20);
    assert.deepEqual(events.map(event => event.event_name), ['gas_threshold_crossed', 'incident_started']);
    const status = runtime.scenarioStatus(true)!;
    assert.equal(status.checks.find(check => check.id === 'warning')!.status, 'passed');
    assert.equal(status.checks.find(check => check.id === 'alarm')!.status, 'passed');
    assert.ok(status.points.length > 50, 'the chart has the 2 s samples');

    const stopped = runtime.stopScenario()!;
    assert.equal(stopped.status, 'stopped');
});

test('a flame from the Console is an emergency within two sensor samples (firmware debounce)', async t => {
    const start = Date.parse('2026-04-20T14:00:00+07:00');
    t.mock.timers.enable({ apis: ['setTimeout', 'Date'], now: start });
    const { runtime, events } = offlineRuntime('prod_hazard_mitigation');
    t.after(async () => { await runtime.dispose(); t.mock.timers.reset(); });
    for (let second = 0; second < 32; second += 2) { t.mock.timers.tick(2000); await flush(); }
    await runtime.applyEnvironmentAction({ type: 'intervene', changes: { flame: true } });
    for (let second = 0; second < 4; second += 2) { t.mock.timers.tick(2000); await flush(); }
    const hazard = (runtime as any).state.instances.hazard.reported;
    assert.equal(hazard.risk_level, 'emergency');
    assert.ok(events.some(event => event.event_name === 'flame_detected'));
    assert.ok(events.some(event => event.event_name === 'incident_started' && event.data.cause === 'flame'));
});
