import type { ProductCatalog } from '../catalog/loader';
import type { DeviceState } from '../generation/telemetry-generator';
import type { DeviceEventDraft } from '../runtime/entrance-controller';
import { CLIMATE_STATIONS, type ClimateRegion } from './climate-data';
import {
    evapotranspirationBetween,
    localTime,
    outdoorClimate,
    referenceEvapotranspiration,
} from './climate';
import {
    COOKING,
    DHT11,
    FIRE,
    FLAME_DEBOUNCE_MS,
    HAZARD_LIMITS,
    KITCHEN,
    lelPpm,
    MQ2,
    mq2MaxPercentLel,
    PUMP,
    RAIN,
    SENSOR_SAMPLE_MS,
    SOIL,
    soilPercent,
    soilTheta,
    TANK,
    totalAvailableWaterMm,
    WIFI,
} from './parameters';
import {
    boundedNoise,
    clamp,
    hash32,
    firstOrderLag,
    indoorPathLoss,
    relativeHumidity,
    roundTo,
    unit,
    vapourPressure,
    wellMixedStep,
} from './physics';

/**
 * The world around one virtual device and the sensors that measure it
 * (docs/architecture/simulator-models.md):
 *
 *   environment (true values)  →  virtual sensor  →  reported value
 *   climate, kitchen, garden,     range, resolution,   what the virtual
 *   tank, rain, Wi-Fi             error, lag, faults   firmware publishes
 *
 * Nothing here is random: noise comes from a hash of the MAC and the sample
 * time, so the same device at the same instant always reads the same value.
 * Interventions (a gas leak, a flame, rain…) are physical causes the Console
 * or a scenario applies; values follow from them through the same model.
 */

export type ProductKind = 'hazard' | 'irrigation' | 'roof' | 'other';
export type Ventilation = 'closed' | 'exhaust';

export interface Ramp {
    /** Value to reach and hold. */
    target: number;
    /** How fast the true value moves toward it, per minute. */
    ratePerMin: number;
}

export interface Interventions {
    gasLeakLitresPerMinute?: number;
    ventilation?: Ventilation;
    flame?: boolean;
    kitchenTemperature?: Ramp;
    kitchenHumidity?: Ramp;
    dhtFault?: boolean;
    mq2Fault?: boolean;
    soilSensorFault?: boolean;
    tankSensorFault?: boolean;
    /** Forced rain; undefined = follow the Gateway's weather for the owner's home. */
    rain?: boolean;
    /** Held mean RSSI; undefined = the device's own path loss. */
    wifiRssi?: number;
}

export interface StepInputs {
    /** Rain at the owner's home as the Gateway knows it (null = unknown → dry). */
    weatherRaining?: boolean | null;
    /** The pump output of the device's own firmware state. */
    pumpRunning?: boolean;
}

export interface HazardFirmwareInputs {
    /** 0 = below warning, 1 = warning band, 2 = alarm band (with hysteresis). */
    gasBand: 0 | 1 | 2;
    mq2State: 'warming_up' | 'ready' | 'fault';
    dhtHealthy: boolean;
    heatHigh: boolean;
    heatRise: boolean;
    humiditySustained: boolean;
}

interface Traits {
    dhtOffsetC: number;
    dhtOffsetRh: number;
    soilOffset: number;
    wifiMeanDbm: number;
    mealStartsHours: number[];
}

const HOUR_MS = 3_600_000;

/**
 * The climate region of a virtual user's home: one of three, fixed by a hash
 * of the account id (so every device of a user is in the same region and a
 * restart keeps it); a device without a virtual owner uses its MAC.
 */
export function homeRegion(ownerAccountId: string | undefined, mac: string): ClimateRegion {
    const regions: ClimateRegion[] = ['north', 'central', 'south'];
    return regions[hash32(`home-region|${ownerAccountId || mac}`) % regions.length];
}

export function productKind(product: ProductCatalog): ProductKind {
    const has = (id: string) => product.capability_instances.some(instance => instance.capability_id === id);
    if (has('gas_measurement') || has('temperature_measurement')) return 'hazard';
    if (has('soil_moisture_measurement')) return 'irrigation';
    if (has('rain_detection')) return 'roof';
    return 'other';
}

function traitsOf(mac: string): Traits {
    const spread = (key: string, limit: number) => (unit(mac, key) * 2 - 1) * limit;
    const distance = WIFI.distanceM[0] + unit(mac, 'wifi-distance') * (WIFI.distanceM[1] - WIFI.distanceM[0]);
    const floors = unit(mac, 'wifi-floor') < WIFI.otherFloorShare ? 1 : 0;
    const loss = indoorPathLoss(WIFI.frequencyMhz, distance, WIFI.powerLossCoefficient, WIFI.floorLossDbPerFloor * floors);
    return {
        dhtOffsetC: spread('dht-offset-c', DHT11.offsetLimitC),
        dhtOffsetRh: spread('dht-offset-rh', DHT11.offsetLimitRh),
        soilOffset: spread('soil-offset', SOIL.sensorOffsetLimit),
        wifiMeanDbm: WIFI.transmitDbm - loss,
        mealStartsHours: COOKING.meals.map((meal, index) => (
            meal.startHour + (spread(`meal-${index}`, meal.jitterMin) / 60)
        )),
    };
}

/** Share (0–1) of a burner's effect on the kitchen air at a local hour. */
function cookingShare(mealStarts: number[], hour: number): number {
    let total = 0;
    COOKING.meals.forEach((meal, index) => {
        const start = mealStarts[index];
        const end = start + meal.durationMin / 60;
        if (hour < start) return;
        const riseTau = COOKING.riseTauMin / 60;
        const decayTau = COOKING.decayTauMin / 60;
        if (hour <= end) {
            total += 1 - Math.exp(-(hour - start) / riseTau);
        } else {
            total += (1 - Math.exp(-(end - start) / riseTau)) * Math.exp(-(hour - end) / decayTau);
        }
    });
    return Math.min(1, total);
}

/** A value that moves at a bounded rate toward a goal (no jumps). */
function approach(current: number, goal: number, ratePerMin: number, dtMs: number): number {
    const maxStep = (ratePerMin * dtMs) / 60_000;
    if (Math.abs(goal - current) <= maxStep) return goal;
    return current + Math.sign(goal - current) * maxStep;
}

const instanceIdOf = (product: ProductCatalog, capabilityId: string): string | undefined =>
    product.capability_instances.find(instance => instance.capability_id === capabilityId)?.instance_id;

export interface EnvironmentOptions {
    mac: string;
    region: ClimateRegion;
    product: ProductCatalog;
    state?: DeviceState;
    nowMs?: number;
    bootedAtMs?: number;
}

export class DeviceEnvironment {
    readonly mac: string;
    readonly region: ClimateRegion;
    readonly kind: ProductKind;
    readonly product: ProductCatalog;
    private readonly traits: Traits;
    private interventions: Interventions = {};
    private lastStepMs: number;
    private bootedAtMs: number;

    // Physical state.
    private gasPpm = 0;
    private temperatureOffsetC = 0;
    private humidityOffset = 0;
    private releaseRates: { temperature: number; humidity: number } = { temperature: FIRE.coolingCPerMin, humidity: 2 };
    private soilWater: number;
    private tankLitres: number;
    private plateWet = false;

    // Sensor state.
    private dhtTemperature: number;
    private dhtHumidity: number;
    private mq2Ppm = 0;
    private readings: Record<string, number | boolean | string | null> = {};

    // Firmware memory.
    private gasBand: 0 | 1 | 2 = 0;
    private heatHigh = false;
    private temperatureHistory: Array<{ at: number; value: number }> = [];
    private humidHighSince: number | null = null;
    private flameRawSince: number | null = null;
    private flameStable = false;
    private rainDetected = false;
    private rainChangeSince: number | null = null;
    private waterAvailability: 'unknown' | 'available' | 'low' | 'empty' = 'unknown';
    private pendingEvents: DeviceEventDraft[] = [];
    private lastWeatherRaining: boolean | null = null;

    constructor(options: EnvironmentOptions) {
        const nowMs = options.nowMs ?? Date.now();
        this.mac = options.mac;
        this.region = options.region;
        this.product = options.product;
        this.kind = productKind(options.product);
        this.traits = traitsOf(options.mac);
        this.lastStepMs = nowMs;
        this.bootedAtMs = options.bootedAtMs ?? nowMs;

        const reported = (capabilityId: string, property: string): unknown => {
            const id = instanceIdOf(options.product, capabilityId);
            return id ? options.state?.instances[id]?.reported[property] : undefined;
        };
        const savedSoil = reported('soil_moisture_measurement', 'moisture_level');
        const soilStart = typeof savedSoil === 'number' && savedSoil >= 0 && savedSoil <= 100
            ? savedSoil - this.traits.soilOffset
            : 48 + unit(this.mac, 'soil-start') * 6;
        this.soilWater = soilTheta(clamp(soilStart, 0, 100));
        const savedLevel = reported('water_level_measurement', 'level_normalized');
        this.tankLitres = (typeof savedLevel === 'number' && savedLevel >= 0 && savedLevel <= 100
            ? savedLevel
            : 60 + unit(this.mac, 'tank-start') * 30) / 100 * TANK.capacityL;
        const savedAvailability = reported('water_level_measurement', 'water_availability');
        if (savedAvailability === 'available' || savedAvailability === 'low' || savedAvailability === 'empty') {
            this.waterAvailability = savedAvailability;
        }
        this.rainDetected = reported('rain_detection', 'rain_detected') === true;
        this.plateWet = this.rainDetected;

        const kitchen = this.kitchenTruth(nowMs);
        this.dhtTemperature = kitchen.temperature;
        this.dhtHumidity = kitchen.humidity;
        this.mq2Ppm = kitchen.mq2Ppm;
        this.sample(nowMs, {});
    }

    // ── Interventions ──────────────────────────────────────────────────────

    get activeInterventions(): Interventions {
        return { ...this.interventions };
    }

    /**
     * Applies physical causes; undefined values release them. The caller steps
     * the model to now first, so the past is integrated with the old causes.
     */
    intervene(changes: Partial<Interventions>): void {
        const next: Interventions = { ...this.interventions };
        for (const [key, value] of Object.entries(changes) as Array<[keyof Interventions, unknown]>) {
            if (value === undefined || value === null) {
                if (key === 'kitchenTemperature' && this.interventions.kitchenTemperature) {
                    this.releaseRates.temperature = Math.max(FIRE.coolingCPerMin, this.interventions.kitchenTemperature.ratePerMin / 2);
                }
                if (key === 'kitchenHumidity' && this.interventions.kitchenHumidity) {
                    this.releaseRates.humidity = this.interventions.kitchenHumidity.ratePerMin;
                }
                delete next[key];
            } else {
                (next as Record<string, unknown>)[key] = value;
            }
        }
        this.interventions = next;
    }

    /** Ends every intervention and puts the kitchen back to its natural state at once (a test reset). */
    resetPhysical(nowMs = Date.now()): void {
        this.interventions = {};
        this.gasPpm = 0;
        this.temperatureOffsetC = 0;
        this.humidityOffset = 0;
        const kitchen = this.kitchenTruth(nowMs);
        this.mq2Ppm = kitchen.mq2Ppm;
        this.dhtTemperature = kitchen.temperature;
        this.dhtHumidity = kitchen.humidity;
        this.temperatureHistory = [];
        this.humidHighSince = null;
        this.lastStepMs = nowMs;
        this.sample(nowMs, {});
    }

    /** A power cycle: sensors warm up again (MQ-2 30 s) and uptime restarts. */
    reboot(nowMs = Date.now()): void {
        this.bootedAtMs = nowMs;
    }

    get bootedAt(): number {
        return this.bootedAtMs;
    }

    /** Sets the soil water (normalized %) as a test's initial condition. */
    setSoilPercent(percent: number): void {
        this.soilWater = soilTheta(clamp(percent, 0, 100) - this.traits.soilOffset);
    }

    setTankPercent(percent: number): void {
        this.tankLitres = (clamp(percent, 0, 100) / 100) * TANK.capacityL;
    }

    /**
     * True while something is changing faster than telemetry can follow: the
     * runtime then samples every 2 s like the firmware's sensor loop.
     */
    needsFastSampling(nowMs = Date.now()): boolean {
        const i = this.interventions;
        if (i.gasLeakLitresPerMinute || i.flame || i.kitchenTemperature || i.kitchenHumidity) return true;
        if (this.temperatureOffsetC !== 0 || this.humidityOffset !== 0) return true;
        if (this.gasPpm > lelPpm() * 0.005) return true;
        if (Math.abs(this.mq2Ppm - this.kitchenTruth(nowMs).mq2Ppm) > lelPpm() * 0.005) return true;
        if (this.gasBand > 0 || this.heatHigh || this.flameStable) return true;
        if (nowMs - this.bootedAtMs < MQ2.warmUpMs + SENSOR_SAMPLE_MS && this.kind === 'hazard') return true;
        if (this.rainChangeSince !== null && this.plateWet !== this.rainDetected && this.plateWet) return true;
        return false;
    }

    // ── Truth ────────────────────────────────────────────────────────────────

    private raining(): boolean {
        return this.interventions.rain ?? this.lastWeatherRaining ?? false;
    }

    private kitchenTruth(nowMs: number) {
        const outdoor = outdoorClimate(this.region, nowMs);
        const share = cookingShare(this.traits.mealStartsHours, localTime(nowMs).hour);
        const natural = outdoor.temperature + KITCHEN.buildingGainC + COOKING.temperatureRiseC * share;
        const vapour = vapourPressure(outdoor.temperature, outdoor.humidity) + COOKING.vapourRiseKpa * share;
        const temperature = natural + this.temperatureOffsetC;
        const humidity = clamp(relativeHumidity(vapour, temperature) + this.humidityOffset, 0, 100);
        const cookingPpm = (COOKING.mq2RisePercentLel / 100) * lelPpm() * share;
        return {
            outdoor,
            natural,
            naturalHumidity: relativeHumidity(vapour, natural),
            temperature,
            humidity,
            cookingShare: share,
            mq2Ppm: this.gasPpm + cookingPpm,
        };
    }

    // ── Time step ────────────────────────────────────────────────────────────

    /**
     * Advances the physics to [nowMs] and samples every sensor once. A second
     * call at the same instant only samples again (a cause just applied shows
     * at once, as the firmware's next read would).
     */
    step(nowMs: number, inputs: StepInputs): void {
        if (inputs.weatherRaining !== undefined) this.lastWeatherRaining = inputs.weatherRaining;
        const dtMs = nowMs - this.lastStepMs;
        if (dtMs < 0) return;
        if (dtMs > 0) {
            const hours = dtMs / HOUR_MS;
            this.lastStepMs = nowMs;
            if (this.kind === 'hazard') this.stepKitchen(nowMs, dtMs, hours);
            if (this.kind === 'irrigation') this.stepGarden(nowMs, dtMs, hours, inputs.pumpRunning === true);
        }
        this.sample(nowMs, inputs);
    }

    private stepKitchen(nowMs: number, dtMs: number, hours: number): void {
        const i = this.interventions;
        // Gas in the sensor zone: well-mixed box with the leak (and a fire's smoke) as source.
        const ach = KITCHEN.airChangesPerHour[i.ventilation ?? 'closed'];
        const litresPerMinute = (i.gasLeakLitresPerMinute ?? 0)
            + (i.flame ? FIRE.smokeEquivalentLitresPerMinute : 0);
        const sourceM3H = (litresPerMinute * 60) / 1000;
        const steadyPpm = (sourceM3H / (ach * KITCHEN.sensorZoneM3)) * 1_000_000;
        this.gasPpm = Math.min(1_000_000, wellMixedStep(this.gasPpm, steadyPpm, ach, hours));

        // Air temperature: ramps toward a held value, or back to the natural one.
        const natural = this.kitchenTruth(nowMs);
        const temperatureRamp = i.kitchenTemperature
            ?? (i.flame ? { target: FIRE.peakTemperatureC, ratePerMin: FIRE.heatRateCPerMin } : undefined);
        const goal = temperatureRamp ? temperatureRamp.target - natural.natural : 0;
        this.temperatureOffsetC = approach(this.temperatureOffsetC, goal,
            temperatureRamp?.ratePerMin ?? this.releaseRates.temperature, dtMs);
        const humidityGoal = i.kitchenHumidity ? i.kitchenHumidity.target - natural.naturalHumidity : 0;
        this.humidityOffset = approach(this.humidityOffset, humidityGoal,
            i.kitchenHumidity?.ratePerMin ?? this.releaseRates.humidity, dtMs);

        // Sensors with their time constants.
        const truth = this.kitchenTruth(nowMs);
        const seconds = dtMs / 1000;
        if (!i.dhtFault) {
            this.dhtTemperature = firstOrderLag(this.dhtTemperature, truth.temperature, seconds, DHT11.tauTemperatureS);
            this.dhtHumidity = firstOrderLag(this.dhtHumidity, truth.humidity, seconds, DHT11.tauHumidityS);
        }
        if (!i.mq2Fault) this.mq2Ppm = firstOrderLag(this.mq2Ppm, truth.mq2Ppm, seconds, MQ2.tauS);
    }

    private stepGarden(nowMs: number, dtMs: number, hours: number, pumpRunning: boolean): void {
        const taw = totalAvailableWaterMm();
        const depthMm = SOIL.rootDepthM * 1000;
        let waterMm = this.soilWater * depthMm;
        // FAO-56 single crop coefficient with water stress (eq. 84, p = 0.4).
        const fieldMm = SOIL.fieldCapacity * depthMm;
        const depletion = Math.max(0, fieldMm - waterMm);
        const p = 0.4;
        const ks = clamp((taw - depletion) / ((1 - p) * taw), 0, 1);
        const raining = this.raining();
        const et = raining ? 0 : SOIL.cropCoefficient * ks
            * evapotranspirationBetween(referenceEvapotranspiration(this.region, nowMs), nowMs - dtMs, nowMs);
        const rain = raining ? RAIN.rateMmH * hours : 0;
        let pumped = 0;
        if (pumpRunning && this.tankLitres > 0) {
            const litres = Math.min(this.tankLitres, (PUMP.litresPerMinute * dtMs) / 60_000);
            this.tankLitres -= litres;
            pumped = litres / SOIL.gardenAreaM2;
        }
        waterMm += rain + pumped - et;
        // Above field capacity the excess drains (deep percolation).
        if (waterMm > fieldMm) waterMm = fieldMm + (waterMm - fieldMm) * Math.exp(-hours / SOIL.drainageTauH);
        const wiltMm = SOIL.wiltingPoint * depthMm * 0.5;
        this.soilWater = clamp(waterMm, wiltMm, SOIL.saturation * depthMm) / depthMm;
    }

    // ── Sensors and firmware memory ─────────────────────────────────────────

    private noise(channel: string, nowMs: number, sigma: number, limit: number): number {
        return boundedNoise(this.mac, `${channel}:${Math.floor(nowMs / SENSOR_SAMPLE_MS)}`, sigma, limit);
    }

    private sample(nowMs: number, inputs: StepInputs): void {
        if (inputs.weatherRaining !== undefined) this.lastWeatherRaining = inputs.weatherRaining;
        const i = this.interventions;
        const out = this.readings;

        if (this.kind === 'hazard') {
            // DHT11: last valid value kept while a read fails (firmware keeps it too).
            if (!i.dhtFault) {
                out.temperature = clamp(roundTo(this.dhtTemperature + this.traits.dhtOffsetC
                    + this.noise('t', nowMs, DHT11.noiseSigmaC, DHT11.accuracyC - DHT11.offsetLimitC),
                DHT11.resolution), ...DHT11.temperatureRangeC);
                out.humidity = clamp(roundTo(this.dhtHumidity + this.traits.dhtOffsetRh
                    + this.noise('h', nowMs, DHT11.noiseSigmaRh, 1),
                DHT11.resolution), ...DHT11.humidityRange);
            }
            const mq2State = i.mq2Fault ? 'fault' : nowMs - this.bootedAtMs < MQ2.warmUpMs ? 'warming_up' : 'ready';
            if (mq2State === 'ready') {
                const percent = (this.mq2Ppm / lelPpm()) * 100
                    + this.noise('g', nowMs, MQ2.noiseSigmaPercentLel, MQ2.noiseLimitPercentLel);
                out.gas_level = roundTo(clamp(percent, 0, mq2MaxPercentLel()), 0.1);
            } else if (mq2State === 'warming_up') {
                // Like the firmware: a heater not yet at temperature gives no reading.
                out.gas_level = null;
            }
            out.mq2_state = mq2State;

            // Flame sensor, debounced like the firmware.
            const flameRaw = i.flame === true;
            if (flameRaw !== this.flameStable) {
                this.flameRawSince ??= nowMs;
                if (nowMs - this.flameRawSince >= FLAME_DEBOUNCE_MS) {
                    this.flameStable = flameRaw;
                    this.flameRawSince = null;
                    if (flameRaw) this.pendingEvents.push({ instance_id: this.instance('flame_detection'), event_name: 'flame_detected', data: {} });
                }
            } else {
                this.flameRawSince = null;
            }
            out.flame_detected = this.flameStable;

            this.updateHazardMemory(nowMs, mq2State);
        }

        if (this.kind === 'irrigation') {
            if (!i.soilSensorFault) {
                out.moisture_level = roundTo(clamp(soilPercent(this.soilWater) + this.traits.soilOffset
                    + this.noise('soil', nowMs, SOIL.sensorNoiseSigma, 1), 0, 100), 0.1);
            }
            out.soil_state = i.soilSensorFault ? 'fault' : 'ready';
            if (!i.tankSensorFault) {
                const level = roundTo(clamp((100 * this.tankLitres) / TANK.capacityL
                    + this.noise('tank', nowMs, TANK.sensorNoiseSigma, 1), 0, 100), 0.1);
                out.level_normalized = level;
                this.updateWaterAvailability(level);
            }
            out.tank_state = i.tankSensorFault ? 'fault' : 'ready';
            out.water_availability = i.tankSensorFault ? 'unknown' : this.waterAvailability;
        }

        if (this.kind === 'roof') this.updateRain(nowMs);

        const mean = i.wifiRssi ?? this.traits.wifiMeanDbm;
        out.wifi_rssi = clamp(Math.round(mean + this.noise('rssi', nowMs, WIFI.fadingSigmaDb, WIFI.fadingLimitDb)), -120, 0);
    }

    private instance(capabilityId: string): string {
        return instanceIdOf(this.product, capabilityId) ?? capabilityId;
    }

    private updateHazardMemory(nowMs: number, mq2State: string): void {
        const reading = Number(this.readings.gas_level ?? 0);
        const L = HAZARD_LIMITS;
        const previousBand = this.gasBand;
        let band: 0 | 1 | 2 = 0;
        if (reading >= L.gasAlarmPercentLel
            || (previousBand === 2 && reading >= L.gasAlarmPercentLel - L.gasHysteresisPercentLel)) {
            band = 2;
        } else if (reading >= L.gasWarningPercentLel
            || (previousBand >= 1 && reading >= L.gasWarningPercentLel - L.gasHysteresisPercentLel)) {
            band = 1;
        }
        // A warming or faulty MQ-2 is not evaluated (firmware hazard_risk.cpp):
        // the band stays as it was, 0 after power-on.
        if (mq2State !== 'ready') band = previousBand;
        if (band > 0 && previousBand === 0) {
            // One MQ-2 channel: with a flame it is smoke, without one it is gas.
            const smoke = this.flameStable;
            this.pendingEvents.push({
                instance_id: this.instance(smoke ? 'smoke_measurement' : 'gas_measurement'),
                event_name: smoke ? 'smoke_threshold_crossed' : 'gas_threshold_crossed',
                data: { level: reading },
            });
        }
        this.gasBand = band;

        if (!this.interventions.dhtFault) {
            const temperature = Number(this.readings.temperature);
            this.heatHigh = temperature >= L.heatWarningC
                || (this.heatHigh && temperature >= L.heatWarningC - L.heatHysteresisC);
            this.temperatureHistory.push({ at: nowMs, value: temperature });
            while (this.temperatureHistory.length > 0 && this.temperatureHistory[0].at < nowMs - L.heatRiseWindowMs) {
                this.temperatureHistory.shift();
            }
            const humidity = Number(this.readings.humidity);
            if (humidity >= L.humidityWarning) this.humidHighSince ??= nowMs;
            else this.humidHighSince = null;
        }
    }

    private updateWaterAvailability(level: number): void {
        const previous = this.waterAvailability;
        const h = TANK.hysteresisPercent;
        let next: typeof previous;
        if (level <= TANK.emptyPercent || (previous === 'empty' && level < TANK.emptyPercent + h)) next = 'empty';
        else if (level < TANK.lowPercent || ((previous === 'low' || previous === 'empty') && level < TANK.lowPercent + h)) next = 'low';
        else next = 'available';
        if (next !== previous && previous !== 'unknown') {
            this.pendingEvents.push({
                instance_id: this.instance('water_level_measurement'),
                event_name: 'water_availability_changed',
                data: { from: previous, to: next },
            });
        }
        this.waterAvailability = next;
    }

    private updateRain(nowMs: number): void {
        const wet = this.raining();
        if (wet !== this.plateWet) {
            this.plateWet = wet;
            this.rainChangeSince = nowMs;
        }
        if (this.plateWet !== this.rainDetected && this.rainChangeSince !== null) {
            const needed = this.plateWet ? RAIN.wetDebounceMs : RAIN.dryDebounceMs;
            if (nowMs - this.rainChangeSince >= needed) {
                this.rainDetected = this.plateWet;
                this.rainChangeSince = null;
                this.pendingEvents.push({
                    instance_id: this.instance('rain_detection'),
                    event_name: this.rainDetected ? 'rain_started' : 'rain_stopped',
                    data: {},
                });
            }
        }
        this.readings.rain_detected = this.rainDetected;
    }

    // ── Outputs ──────────────────────────────────────────────────────────────

    /** Firmware events produced by the last samples (taken once). */
    takeEvents(): DeviceEventDraft[] {
        const events = this.pendingEvents;
        this.pendingEvents = [];
        return events;
    }

    hazardInputs(nowMs = this.lastStepMs): HazardFirmwareInputs {
        const history = this.temperatureHistory;
        const latest = history.at(-1)?.value;
        const lowest = history.reduce((min, item) => Math.min(min, item.value), Number.POSITIVE_INFINITY);
        return {
            gasBand: this.gasBand,
            mq2State: String(this.readings.mq2_state || 'ready') as HazardFirmwareInputs['mq2State'],
            dhtHealthy: !this.interventions.dhtFault,
            heatHigh: this.heatHigh,
            heatRise: latest !== undefined && latest - lowest >= HAZARD_LIMITS.heatRiseC,
            humiditySustained: this.humidHighSince !== null
                && nowMs - this.humidHighSince >= HAZARD_LIMITS.humiditySustainMs,
        };
    }

    /** Writes the sensor readings into [state] (mutated); true when something changed. */
    writeReadings(state: DeviceState): boolean {
        let changed = false;
        const set = (capabilityId: string, property: string, value: unknown) => {
            if (value === undefined) return;
            const id = instanceIdOf(this.product, capabilityId);
            if (!id) return;
            state.instances[id] ||= { reported: {}, desired: {} };
            if (state.instances[id].reported[property] === value) return;
            state.instances[id].reported[property] = value;
            changed = true;
        };
        const r = this.readings;
        if (this.kind === 'hazard') {
            set('temperature_measurement', 'temperature', r.temperature);
            set('humidity_measurement', 'humidity', r.humidity);
            set('gas_measurement', 'gas_level', r.gas_level);
            set('smoke_measurement', 'smoke_level', r.gas_level);
            set('gas_measurement', 'calibration_state', r.mq2_state);
            set('smoke_measurement', 'calibration_state', r.mq2_state);
            set('flame_detection', 'flame_detected', r.flame_detected);
        }
        if (this.kind === 'irrigation') {
            set('soil_moisture_measurement', 'moisture_level', r.moisture_level);
            set('soil_moisture_measurement', 'sensor_state', r.soil_state);
            set('water_level_measurement', 'level_normalized', r.level_normalized);
            set('water_level_measurement', 'water_availability', r.water_availability);
            set('water_level_measurement', 'sensor_state', r.tank_state);
        }
        if (this.kind === 'roof') set('rain_detection', 'rain_detected', r.rain_detected);
        const system = state.diagnostics.system;
        if (system && 'wifi_rssi' in system && system.wifi_rssi !== r.wifi_rssi) {
            system.wifi_rssi = r.wifi_rssi;
            changed = true;
        }
        return changed;
    }

    /** What the Console shows: the true environment next to what the sensors report. */
    snapshot(nowMs = this.lastStepMs) {
        const station = CLIMATE_STATIONS[this.region];
        const time = localTime(nowMs);
        const outdoor = outdoorClimate(this.region, nowMs);
        const raining = this.raining();
        const base = {
            region: this.region,
            region_label: station.label,
            station: station.station,
            month: time.month + 1,
            monthly_normals: {
                mean_c: station.monthly.mean[time.month],
                max_c: station.monthly.max[time.month],
                min_c: station.monthly.min[time.month],
                humidity: station.monthly.humidity[time.month],
            },
            outdoor: {
                temperature_c: round1(outdoor.temperature),
                humidity: round1(outdoor.humidity),
                raining,
                rain_source: this.interventions.rain !== undefined
                    ? 'console' as const
                    : this.lastWeatherRaining === null ? 'unknown' as const : 'gateway' as const,
            },
            wifi: {
                mean_dbm: round1(this.interventions.wifiRssi ?? this.traits.wifiMeanDbm),
                reported_dbm: this.readings.wifi_rssi,
            },
            interventions: this.activeInterventions,
            fast_sampling: this.needsFastSampling(nowMs),
        };
        if (this.kind === 'hazard') {
            const truth = this.kitchenTruth(nowMs);
            return {
                ...base,
                kitchen: {
                    temperature_c: round1(truth.temperature),
                    humidity: round1(truth.humidity),
                    gas_percent_lel: round1((truth.mq2Ppm / lelPpm()) * 100),
                    gas_ppm: Math.round(truth.mq2Ppm),
                    cooking: truth.cookingShare > 0.05,
                    flame: this.interventions.flame === true,
                    ventilation_ach: KITCHEN.airChangesPerHour[this.interventions.ventilation ?? 'closed'],
                    sensor_offsets: { temperature_c: round1(this.traits.dhtOffsetC), humidity: round1(this.traits.dhtOffsetRh) },
                },
                firmware: this.hazardInputs(nowMs),
            };
        }
        if (this.kind === 'irrigation') {
            return {
                ...base,
                garden: {
                    soil_percent: round1(soilPercent(this.soilWater)),
                    soil_theta: Math.round(this.soilWater * 1000) / 1000,
                    depletion_percent: round1(100 * clamp((SOIL.fieldCapacity - this.soilWater)
                        / (SOIL.fieldCapacity - SOIL.wiltingPoint), 0, 1)),
                    et0_mm_day: round1(referenceEvapotranspiration(this.region, nowMs)),
                    tank_litres: round1(this.tankLitres),
                    tank_percent: round1((100 * this.tankLitres) / TANK.capacityL),
                },
            };
        }
        if (this.kind === 'roof') {
            return { ...base, roof: { plate_wet: this.plateWet, rain_detected: this.rainDetected } };
        }
        return base;
    }
}

const round1 = (value: number) => Math.round(value * 10) / 10;

/**
 * Reported values the environment model and its sensors produce. They are
 * not patched by hand: a hand-typed 125 °C is what this model replaces. The
 * Console changes them through physical causes (POST …/environment).
 */
const MODEL_OWNED: Record<string, string[]> = {
    temperature_measurement: ['temperature'],
    humidity_measurement: ['humidity'],
    gas_measurement: ['gas_level', 'calibration_state'],
    smoke_measurement: ['smoke_level', 'calibration_state'],
    flame_detection: ['flame_detected'],
    soil_moisture_measurement: ['moisture_level', 'sensor_state'],
    water_level_measurement: ['level_normalized', 'water_availability', 'sensor_state'],
    rain_detection: ['rain_detected'],
    hazard_controller: ['risk_level'],
};
const MODEL_OWNED_DIAGNOSTICS = ['wifi_rssi', 'uptime'];

/** The first model-owned value a state patch would overwrite ("instance.property"), if any. */
export function findModelOwnedPatch(
    product: ProductCatalog,
    patch: { instances?: Record<string, { reported?: Record<string, unknown> }>; diagnostics?: Record<string, Record<string, unknown>> },
): string | null {
    for (const [instanceId, envelope] of Object.entries(patch.instances || {})) {
        const capability = product.capability_instances.find(instance => instance.instance_id === instanceId)?.capability_id;
        const owned = capability ? MODEL_OWNED[capability] : undefined;
        for (const property of Object.keys(envelope.reported || {})) {
            if (owned?.includes(property)) return `${instanceId}.${property}`;
        }
    }
    for (const [instanceId, values] of Object.entries(patch.diagnostics || {})) {
        for (const property of Object.keys(values)) {
            if (MODEL_OWNED_DIAGNOSTICS.includes(property)) return `${instanceId}.${property}`;
        }
    }
    return null;
}
