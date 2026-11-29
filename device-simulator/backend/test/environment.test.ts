import assert from 'node:assert/strict';
import test from 'node:test';
import { CLIMATE_STATIONS, CLIMATE_REGIONS } from '../src/environment/climate-data';
import { dailyTemperatures, evapotranspirationBetween, outdoorClimate, referenceEvapotranspiration } from '../src/environment/climate';
import { DeviceEnvironment, findModelOwnedPatch, homeRegion } from '../src/environment/home-model';
import { detachedHoseLitresPerMinute, lelPpm, mq2MaxPercentLel, totalAvailableWaterMm, unlitBurnerLitresPerMinute } from '../src/environment/parameters';
import { indoorPathLoss, roundTo, saturationVapourPressure, wellMixedStep, wellMixedTimeTo } from '../src/environment/physics';
import { WeatherFeed } from '../src/environment/weather-feed';
import { evolveState, generateInitialState } from '../src/generation/telemetry-generator';
import { hazardIncidentOperation, hazardTransitionEvents, reconcileHazardSafetyState } from '../src/runtime/hazard-siren';
import { advanceIrrigation, initializeIrrigation } from '../src/runtime/irrigation-controller';
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { compileCatalog, loadCatalogV2 } = require('../../../shared/catalog-v2');

const products = compileCatalog(loadCatalogV2()).product_index as Record<string, any>;
const hazard = products.prod_hazard_mitigation;
const HOUR = 3_600_000;
const at = (iso: string) => Date.parse(iso);

test('QCVN tables: hourly profiles are shifted onto the monthly means and blend across months', () => {
    for (const region of CLIMATE_REGIONS) {
        for (let month = 0; month < 12; month += 1) {
            const day = Date.UTC(2026, month, 15) - 7 * HOUR;
            let temperature = 0;
            let humidity = 0;
            for (let hour = 0; hour < 24; hour += 1) {
                const value = outdoorClimate(region, day + hour * HOUR);
                temperature += value.temperature / 24;
                humidity += value.humidity / 24;
            }
            assert.ok(Math.abs(temperature - CLIMATE_STATIONS[region].monthly.mean[month]) < 0.05, `${region} month ${month + 1} T`);
            assert.ok(Math.abs(humidity - CLIMATE_STATIONS[region].monthly.humidity[month]) < 0.2, `${region} month ${month + 1} RH`);
        }
        // Midnight of a month change: no step (Hà Nội Nov → Dec differs by 3.6 °C in the mean).
        const boundary = Date.UTC(2026, 11, 1) - 7 * HOUR;
        const before = outdoorClimate(region, boundary - 60_000).temperature;
        const after = outdoorClimate(region, boundary + 60_000).temperature;
        assert.ok(Math.abs(after - before) < 0.1, `${region} continuous at the month change`);
    }
});

test('Hargreaves ET0 stays in the FAO-56 ranges for humid tropics and its daily integral is exact', () => {
    const hanoiJanuary = referenceEvapotranspiration('north', at('2026-01-15T12:00:00+07:00'));
    const canThoApril = referenceEvapotranspiration('south', at('2026-04-15T12:00:00+07:00'));
    assert.ok(hanoiJanuary > 1.5 && hanoiJanuary < 3, `Hà Nội January ${hanoiJanuary}`);
    assert.ok(canThoApril > 4 && canThoApril < 6, `Cần Thơ April ${canThoApril}`);
    const day = at('2026-04-15T00:00:00+07:00');
    const total = evapotranspirationBetween(canThoApril, day, day + 24 * HOUR);
    assert.ok(Math.abs(total - canThoApril) < 1e-9);
    const stepped = Array.from({ length: 96 }, (_, index) => evapotranspirationBetween(canThoApril, day + index * 15 * 60_000, day + (index + 1) * 15 * 60_000))
        .reduce((sum, value) => sum + value, 0);
    assert.ok(Math.abs(stepped - canThoApril) < 1e-9, 'any step length gives the same total');
    assert.ok(dailyTemperatures('central', day).max > dailyTemperatures('central', day).min);
});

test('physics helpers match their equations', () => {
    assert.ok(Math.abs(saturationVapourPressure(20) - 2.338) < 0.002, 'FAO-56 table 2.3: e°(20 °C) = 2.338 kPa');
    const steady = 1000;
    assert.ok(Math.abs(wellMixedStep(0, steady, 2, 0.5) - steady * (1 - Math.exp(-1))) < 1e-9);
    assert.ok(Math.abs(wellMixedTimeTo(0, 500, steady, 2) - Math.log(2) / 2) < 1e-12);
    assert.equal(wellMixedTimeTo(0, 1500, steady, 2), Number.POSITIVE_INFINITY, 'never above the steady state');
    assert.ok(Math.abs(indoorPathLoss(2437, 10, 28, 0) - (20 * Math.log10(2437) + 28 - 28)) < 1e-9);
    assert.equal(roundTo(10.25, 0.1), 10.3);
    assert.equal(String(roundTo(10.2, 0.1)), '10.2');
    assert.ok(Math.abs(unlitBurnerLitresPerMinute() - 1.48) < 0.01);
    assert.ok(Math.abs(detachedHoseLitresPerMinute() - 11.36) < 0.01);
    assert.equal(lelPpm(), 19_000);
    assert.ok(Math.abs(mq2MaxPercentLel() - 52.63) < 0.01);
    assert.ok(Math.abs(totalAvailableWaterMm() - 45.9) < 0.01);
});

test('a normal day never warns: every region and month, devices with any sensor error', () => {
    for (const region of CLIMATE_REGIONS) {
        for (const month of [0, 3, 6, 9, 11]) {
            for (const mac of ['AA:00:00:00:00:08', 'AA:00:00:00:00:1A', 'AA:00:00:00:00:1E']) {
                const start = Date.UTC(2026, month, 10) - 7 * HOUR;
                let state = generateInitialState(hazard);
                const environment = new DeviceEnvironment({ mac, region, product: hazard, state, nowMs: start, bootedAtMs: start - HOUR });
                const seen = new Set<string>();
                const events: string[] = [];
                for (let t = start; t <= start + 24 * HOUR; t += 15_000) {
                    environment.step(t, {});
                    const previous = state;
                    state = reconcileHazardSafetyState(evolveState(state, hazard, environment, 0), hazard, t, environment.hazardInputs(t));
                    seen.add(String(state.instances.hazard.reported.risk_level));
                    events.push(...environment.takeEvents().map(event => event.event_name),
                        ...hazardTransitionEvents(previous, state, hazard).map(event => event.event_name));
                    const temperature = Number(state.instances.kitchen_temperature.reported.temperature);
                    const humidity = Number(state.instances.kitchen_humidity.reported.humidity);
                    assert.ok(Number.isInteger(temperature) && temperature >= 0 && temperature <= 50);
                    assert.ok(Number.isInteger(humidity) && humidity >= 20 && humidity <= 90);
                    assert.ok(Number(state.instances.kitchen_gas.reported.gas_level) < 3);
                }
                assert.deepEqual([...seen], ['normal'], `${region} month ${month + 1} ${mac}`);
                assert.deepEqual(events, []);
            }
        }
    }
});

test('sensors saturate at their datasheet range instead of reporting impossible values', () => {
    const now = at('2026-07-01T12:00:00+07:00');
    const environment = new DeviceEnvironment({ mac: 'AA:00:00:00:00:08', region: 'south', product: hazard, nowMs: now, bootedAtMs: now - HOUR });
    environment.intervene({ kitchenTemperature: { target: 90, ratePerMin: 60 }, kitchenHumidity: { target: 100, ratePerMin: 60 }, gasLeakLitresPerMinute: 60 });
    for (let t = now; t <= now + 10 * 60_000; t += 2_000) environment.step(t, {});
    const state = evolveState(generateInitialState(hazard), hazard, environment, 0);
    assert.equal(state.instances.kitchen_temperature.reported.temperature, 50);
    assert.ok(Number(state.instances.kitchen_humidity.reported.humidity) <= 90);
    assert.ok(Number(state.instances.kitchen_gas.reported.gas_level) <= 52.7);
    assert.equal(state.instances.kitchen_smoke.reported.smoke_level, state.instances.kitchen_gas.reported.gas_level, 'one MQ-2 channel');
});

test('the MQ-2 warms up for 30 s after power-on: sensor fault, then ready', () => {
    const now = at('2026-07-01T12:00:00+07:00');
    const environment = new DeviceEnvironment({ mac: 'AA:00:00:00:00:01', region: 'north', product: hazard, nowMs: now, bootedAtMs: now });
    let state = reconcileHazardSafetyState(evolveState(generateInitialState(hazard), hazard, environment, 0), hazard, now, environment.hazardInputs(now));
    assert.equal(state.instances.kitchen_gas.reported.calibration_state, 'warming_up');
    assert.equal(state.instances.hazard.reported.risk_level, 'sensor_fault');
    environment.step(now + 30_500, {});
    state = reconcileHazardSafetyState(evolveState(state, hazard, environment, 30), hazard, now + 30_500, environment.hazardInputs(now + 30_500));
    assert.equal(state.instances.kitchen_gas.reported.calibration_state, 'ready');
    assert.equal(state.instances.hazard.reported.risk_level, 'normal');
});

test('incidents follow the catalog constraints and report their lifecycle', () => {
    const state = generateInitialState(hazard);
    state.instances.kitchen_gas.reported.gas_level = 30;
    const alarm = reconcileHazardSafetyState(state, hazard, 1_000);
    const id = String(alarm.instances.hazard.reported.active_incident_id);
    assert.deepEqual(hazardTransitionEvents(state, alarm, hazard).map(event => [event.event_name, event.data.cause]), [['incident_started', 'gas']]);
    const operation = (name: string, incidentId = id) => ({ instance_id: 'hazard', operation_name: name, input: { incident_id: incidentId } });
    assert.throws(() => hazardIncidentOperation(alarm, hazard, operation('acknowledge_incident', 'other')), /does not match/);
    const acknowledged = hazardIncidentOperation(alarm, hazard, operation('acknowledge_incident'))!;
    assert.equal(acknowledged.state.instances.hazard.reported.incident_state, 'acknowledged');
    assert.deepEqual(acknowledged.events[0].data, { incident_id: id, source: 'remote' });
    assert.throws(() => hazardIncidentOperation(acknowledged.state, hazard, operation('reset_incident')), /still present/);
    acknowledged.state.instances.kitchen_gas.reported.gas_level = 2;
    const cleared = reconcileHazardSafetyState(acknowledged.state, hazard, 2_000);
    assert.equal(cleared.instances.hazard.reported.incident_state, 'acknowledged', 'an incident stays open until reset');
    const reset = hazardIncidentOperation(cleared, hazard, operation('reset_incident'))!;
    assert.equal(reset.state.instances.hazard.reported.incident_state, 'idle');
    assert.equal(reset.state.instances.hazard.reported.active_incident_id, null);
    assert.equal(reset.events[0].event_name, 'incident_resolved');
});

test('automatic watering held back is reported once per cause, not every second', () => {
    const product = products.prod_irrigation_manager;
    let state = generateInitialState(product);
    state.instances.irrigation_automation.reported.control_mode = 'automatic';
    state.instances.main_garden.reported.moisture_level = 40;
    state.instances.reservoir.reported.water_availability = 'low';
    let session = initializeIrrigation(state, product)!.session;
    const names: string[] = [];
    for (let second = 0; second < 30; second += 1) {
        const next = advanceIrrigation(state, session, product, 1_000 + second * 1_000);
        state = next.state;
        session = next.session;
        names.push(...next.events.map(event => `${event.event_name}:${event.data.reason}`));
    }
    assert.deepEqual(names, ['automatic_watering_suppressed:low_water']);
});

test('model-owned readings cannot be typed in by hand', () => {
    assert.equal(findModelOwnedPatch(hazard, { instances: { kitchen_temperature: { reported: { temperature: 125 } } } }), 'kitchen_temperature.temperature');
    assert.equal(findModelOwnedPatch(hazard, { diagnostics: { system: { wifi_rssi: -80 } } }), 'system.wifi_rssi');
    assert.equal(findModelOwnedPatch(products.prod_roof_controller, { instances: { roof_automation: { reported: { control_mode: 'automatic' } } } }), null);
});

test('every virtual user lives in one of three regions, the same for all its devices', () => {
    const counts = { north: 0, central: 0, south: 0 };
    for (let index = 0; index < 3000; index += 1) counts[homeRegion(`00000000-0000-4000-8000-${String(index).padStart(12, '0')}`, 'AA')] += 1;
    for (const count of Object.values(counts)) assert.ok(count > 850 && count < 1150, JSON.stringify(counts));
    assert.equal(homeRegion('account-1', 'AA:00'), homeRegion('account-1', 'BB:11'));
});

test('the weather feed reads each account at most once per period, a few at a time', async () => {
    let calls = 0;
    let concurrent = 0;
    let peak = 0;
    const feed = new WeatherFeed(60_000, 2, {
        async read() {
            calls += 1;
            concurrent += 1;
            peak = Math.max(peak, concurrent);
            await new Promise(resolve => setTimeout(resolve, 5));
            concurrent -= 1;
            return true;
        },
    });
    assert.equal(feed.rainingNow(undefined, 'north'), null, 'no virtual owner: unknown');
    const accounts = Array.from({ length: 6 }, (_, index) => `acc-${index}`);
    await Promise.all(accounts.map(account => feed.refreshNow(account, 'south')));
    assert.equal(calls, 6);
    assert.ok(peak <= 2);
    assert.equal(feed.rainingNow('acc-1', 'south'), true);
    assert.equal(calls, 6, 'cached within the period');
});
