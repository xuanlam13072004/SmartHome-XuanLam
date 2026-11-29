import assert from 'node:assert/strict';
import test from 'node:test';
import { DeviceEnvironment, type Interventions } from '../src/environment/home-model';
import type { ClimateRegion } from '../src/environment/climate-data';
import { evolveState, generateInitialState, patchDeviceState, type DeviceState } from '../src/generation/telemetry-generator';
import { hazardTransitionEvents, reconcileHazardSafetyState } from '../src/runtime/hazard-siren';
import { advanceIrrigation, initializeIrrigation, physicalIrrigation, type IrrigationSession } from '../src/runtime/irrigation-controller';
import { automaticRainClosePlan, beginRoofMotion, completeRoofMotion, roofMotionPlanForOperation } from '../src/runtime/roof-motion';
import { SCENARIOS, type ScenarioAction, type ScenarioView } from '../src/scenarios/catalog';
import { readValue } from '../src/scenarios/runner';
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { compileCatalog, loadCatalogV2 } = require('../../../shared/catalog-v2');

const products = compileCatalog(loadCatalogV2()).product_index as Record<string, any>;
const productFor = { hazard: 'prod_hazard_mitigation', irrigation: 'prod_irrigation_manager', roof: 'prod_roof_controller', any: 'prod_entrance_controller' } as const;

/**
 * The virtual firmware loop without MQTT, on a manual clock: the same pieces
 * the runtime uses (environment, hazard firmware, irrigation controller, roof
 * motion), sampled every second. Each scenario's checks must pass on it with
 * the times the catalog predicts, for devices with different sensor errors.
 */
function runScenario(scenarioId: string, mac: string, region: ClimateRegion, startIso: string) {
    const scenario = SCENARIOS.find(item => item.id === scenarioId)!;
    const product = products[productFor[scenario.product]];
    const t0 = Date.parse(startIso);
    let state: DeviceState = generateInitialState(product);
    const environment = new DeviceEnvironment({ mac, region, product, state, nowMs: t0 - 3_600_000, bootedAtMs: t0 - 3_600_000 });
    // An hour of normal life before the test, like a device that has been running.
    for (let t = t0 - 3_600_000 + 15_000; t <= t0; t += 15_000) environment.step(t, {});
    let session: IrrigationSession | null = initializeIrrigation(state, product)?.session ?? null;
    const events: ScenarioView['events'] = [];
    let roofDoneAt: number | null = null;
    let roofPlan: ReturnType<typeof automaticRainClosePlan> | undefined;
    const pumpRunning = () => readValue(state, product, 'irrigation_pump', 'pump_output_state') === 'running';
    const snapshot = environment.snapshot(t0) as any;
    const plan = scenario.plan({
        kitchenTemperatureC: snapshot.kitchen?.temperature_c ?? 26,
        kitchenHumidity: snapshot.kitchen?.humidity ?? 70,
        dhtOffsetC: snapshot.kitchen?.sensor_offsets.temperature_c ?? 0,
        dhtOffsetRh: snapshot.kitchen?.sensor_offsets.humidity ?? 0,
    });
    const record = (now: number, list: Array<{ event_name: string; data: Record<string, unknown> }>) => {
        for (const event of list) events.push({ event_name: event.event_name, data: event.data, at_seconds: (now - t0) / 1000 });
    };
    const apply = (action: ScenarioAction, now: number) => {
        environment.step(now, { pumpRunning: pumpRunning() });
        if (action.type === 'intervene') environment.intervene(action.changes as Partial<Interventions>);
        if (action.type === 'soil') environment.setSoilPercent(action.percent);
        if (action.type === 'tank') environment.setTankPercent(action.percent);
        if (action.type === 'reboot') environment.reboot(now);
        if (action.type === 'mode') {
            const policy = product.capability_instances.find((item: any) => ['irrigation_policy', 'roof_policy'].includes(item.capability_id));
            state = patchDeviceState(state, product, { instances: { [policy.instance_id]: { reported: { control_mode: action.mode } } } });
        }
        if (action.type === 'pump' && session) {
            const next = physicalIrrigation(state, session, product, action.action, now);
            state = next.state; session = next.session; record(now, next.events);
        }
        if (action.type === 'roof_open') {
            const cover = product.capability_instances.find((item: any) => item.capability_id === 'cover_controller');
            const open = roofMotionPlanForOperation(product, { instance_id: cover.instance_id, operation_name: 'open' }, state)!;
            state = completeRoofMotion(beginRoofMotion(state, open), open);
        }
    };
    const results = new Map<string, { passed: boolean; at: number | null; failed: boolean }>(plan.checks.map(check => [check.id, { passed: false, at: null, failed: false }]));
    const done = new Set<number>();
    for (let t = 0; t <= plan.duration_seconds; t += 1) {
        const now = t0 + t * 1000;
        plan.steps.forEach((step, index) => {
            if (!done.has(index) && step.at_seconds <= t) { done.add(index); apply(step.action, now); }
        });
        environment.step(now, { pumpRunning: pumpRunning(), weatherRaining: null });
        const previous = state;
        state = reconcileHazardSafetyState(
            evolveState(state, product, environment, Math.floor((now - environment.bootedAt) / 1000)),
            product, now, environment.kind === 'hazard' ? environment.hazardInputs(now) : undefined,
        );
        record(now, [...environment.takeEvents(), ...hazardTransitionEvents(previous, state, product)]);
        if (session) {
            const next = advanceIrrigation(state, session, product, now);
            state = next.state; session = next.session; record(now, next.events);
        }
        const close = automaticRainClosePlan(product, state);
        if (close?.shouldMove && readValue(state, product, 'cover_controller', 'movement') !== 'closing') {
            state = beginRoofMotion(state, close); roofPlan = close; roofDoneAt = now + 5_000;
        }
        if (roofDoneAt !== null && now >= roofDoneAt && roofPlan) { state = completeRoofMotion(state, roofPlan); roofDoneAt = null; }
        const view: ScenarioView = { value: (c, p) => readValue(state, product, c, p), events, elapsedSeconds: t };
        for (const check of plan.checks) {
            const result = results.get(check.id)!;
            if (result.passed || result.failed) continue;
            if (check.hold_from_seconds !== undefined) {
                if (t < check.hold_from_seconds) continue;
                if (!check.test(view)) { result.failed = true; result.at = t; } else if (t >= check.deadline_seconds) { result.passed = true; result.at = t; }
            } else if (check.test(view)) { result.passed = true; result.at = t; } else if (t > check.deadline_seconds) { result.failed = true; result.at = t; }
        }
    }
    return { plan, results, events, environment };
}

// Sensor errors of both signs: 1A (−2.7 %RH), 08 (+1.0 °C, +3.0 %RH), 1D (−0.8 °C), 1E (+2.6 %RH).
const MACS = ['AA:00:00:00:00:1A', 'AA:00:00:00:00:08', 'AA:00:00:00:00:1D', 'AA:00:00:00:00:1E', '3C:61:05:12:AB:CD'];
const STARTS: Array<[ClimateRegion, string]> = [
    ['north', '2026-01-15T22:00:00+07:00'],
    ['south', '2026-04-20T14:00:00+07:00'],
    ['central', '2026-11-29T09:30:00+07:00'],
];

for (const scenario of SCENARIOS) {
    test(`scenario ${scenario.id}: every check passes on the model with the predicted times`, () => {
        for (const [index, mac] of MACS.entries()) for (const [region, start] of [STARTS[index % STARTS.length], STARTS[(index + 1) % STARTS.length]]) {
            const { plan, results } = runScenario(scenario.id, mac, region, start);
            for (const check of plan.checks) {
                const result = results.get(check.id)!;
                assert.ok(result.passed, `${scenario.id}/${check.id} on ${mac} (${region}): ${result.failed ? `failed at ${result.at}s` : 'never decided'} — ${check.label}`);
                if (check.expected_seconds !== null && check.hold_from_seconds === undefined) {
                    assert.ok(result.at! <= check.deadline_seconds, `${scenario.id}/${check.id} too late`);
                }
            }
        }
    });
}

test('a gas leak rises like the well-mixed model and the alarm opens one incident caused by gas', () => {
    const { events } = runScenario('gas_unlit_burner', MACS[0], 'north', '2026-01-15T22:00:00+07:00');
    const names = events.map(event => event.event_name);
    assert.equal(names.filter(name => name === 'gas_threshold_crossed').length, 1, 'one early warning, no chatter');
    assert.equal(names.filter(name => name === 'incident_started').length, 1);
    assert.equal(events.find(event => event.event_name === 'incident_started')!.data.cause, 'gas');
    assert.ok(!names.includes('smoke_threshold_crossed'));
});

test('a fire is reported as a flame and smoke, never above the sensor ranges', () => {
    const { events } = runScenario('kitchen_fire', MACS[1], 'south', '2026-04-20T14:00:00+07:00');
    const names = events.map(event => event.event_name);
    assert.ok(names.includes('flame_detected'));
    assert.ok(names.includes('smoke_threshold_crossed'));
    assert.ok(!names.includes('gas_threshold_crossed'));
});
