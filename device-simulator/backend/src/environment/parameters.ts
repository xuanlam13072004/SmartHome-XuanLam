/**
 * Every constant of the environment model, the virtual sensors and the
 * virtual firmware, in one place. Each one is either taken from a source
 * (standard, datasheet, textbook, the real firmware or the Product Catalog)
 * or marked ASSUMPTION; docs/architecture/simulator-models.md explains each.
 */

// ── Kitchen (hazard controller) ────────────────────────────────────────────

export const KITCHEN = {
    /** ASSUMPTION: a 10 m² apartment kitchen, 2.5 m high. */
    floorAreaM2: 10,
    heightM: 2.5,
    /**
     * LPG is heavier than air (≈ 2.2 vs 1.2 kg/m³) and pools near the floor,
     * where an LPG detector is installed. ASSUMPTION: the gas mixes in the
     * lowest 0.5 m, so the sensor zone is 10 m² × 0.5 m.
     */
    sensorZoneM3: 5,
    /**
     * TCVN 5687:2024 §5.1.2: in a naturally ventilated room the indoor air
     * should be at most 3 °C warmer than outdoors in the hot season.
     * ASSUMPTION: 2 °C (inside that limit) for heat from people and appliances.
     */
    buildingGainC: 2,
    /**
     * Air changes per hour. Closed: ordinary infiltration of a closed home
     * (ASHRAE 62.2 lineage: 0.35–0.5 ACH). Exhaust: ASHRAE 62.2 continuous
     * kitchen exhaust, 5 ACH of the kitchen volume.
     */
    airChangesPerHour: { closed: 0.5, exhaust: 5 },
} as const;

/** ASSUMPTION: three meals a day (local time), each household shifted a little. */
export const COOKING = {
    meals: [
        { startHour: 6.25, durationMin: 20, jitterMin: 15 },
        { startHour: 11.25, durationMin: 40, jitterMin: 20 },
        { startHour: 17.75, durationMin: 50, jitterMin: 25 },
    ],
    /** ASSUMPTION: a burner warms the kitchen air by up to 3 °C … */
    temperatureRiseC: 3,
    /** … adds water vapour from boiling (partial pressure) … */
    vapourRiseKpa: 0.3,
    /** … and combustion products the MQ-2 sees as ≈ 1 % LEL (below its 300 ppm floor). */
    mq2RisePercentLel: 1,
    riseTauMin: 5,
    decayTauMin: 10,
} as const;

export const LPG = {
    /**
     * OSHA Occupational Chemical Database / NIOSH Pocket Guide, LPG: LEL 2.1 %
     * (propane) and 1.9 % (butane) by volume, IDLH 2000 ppm "10 % of LEL";
     * the lower (more cautious) 1.9 % is used.
     */
    lelPercentVolume: 1.9,
    /** Gas density at 15 °C: propane 1.88, butane 2.45 kg/m³ (1.45–2.0 × air, OSHA); ASSUMPTION: a 50/50 mix ≈ 2.2. */
    densityKgM3: 2.2,
    /** Lower heating value ≈ 46 MJ/kg (propane 46.4, butane 45.7). */
    heatingValueMjKg: 46,
    /** ASSUMPTION: one domestic burner of 2.5 kW. */
    burnerPowerKw: 2.5,
    /** ASSUMPTION: a domestic regulator delivers at most 1.5 kg/h (a detached hose leaks at this rate). */
    regulatorKgH: 1.5,
} as const;

export const lelPpm = (): number => LPG.lelPercentVolume * 10_000;
/** Gas flow of an open burner without flame: P / (LHV · ρ), L/min (≈ 1.5). */
export const unlitBurnerLitresPerMinute = (): number =>
    (LPG.burnerPowerKw / 1000 / LPG.heatingValueMjKg / LPG.densityKgM3) * 1000 * 60;
/** Regulator-limited flow of a detached hose, L/min (≈ 11). */
export const detachedHoseLitresPerMinute = (): number =>
    (LPG.regulatorKgH / LPG.densityKgM3) * 1000 / 60;

// ── Fire (scenario) ─────────────────────────────────────────────────────────

export const FIRE = {
    /**
     * ASSUMPTION: the kitchen air near the sensor warms by 10 °C/min while a
     * pan fire burns, faster than the 8.3 °C/min (15 °F/min) rate-of-rise
     * criterion of heat detectors (UL 521 / FM 3210), which exists because
     * fast-growing fires exceed it.
     */
    heatRateCPerMin: 10,
    peakTemperatureC: 70,
    /** ASSUMPTION: combustion products seen by the MQ-2 as gas at 6 L/min. */
    smokeEquivalentLitresPerMinute: 6,
    /** ASSUMPTION: after the fire is out the air cools back at 2 °C/min. */
    coolingCPerMin: 2,
} as const;

// ── Sensors ─────────────────────────────────────────────────────────────────

/** DHT11 datasheet (Aosong / D-Robotics, "DHT11 Humidity & Temperature Sensor"). */
export const DHT11 = {
    temperatureRangeC: [0, 50] as const,
    humidityRange: [20, 90] as const,
    resolution: 1,
    /** Datasheet accuracy ±2 °C, ±5 %RH. */
    accuracyC: 2,
    accuracyRh: 5,
    /**
     * Fixed per-device error, drawn once from the MAC: at most ±1.5 °C and
     * ±3 %RH; with the noise (cut at ±0.5 °C, ±1 %RH) the total stays inside
     * the datasheet accuracy (±2 °C, ±5 %RH).
     */
    offsetLimitC: 1.5,
    offsetLimitRh: 3,
    noiseSigmaC: 0.25,
    noiseSigmaRh: 0.5,
    /** Response time (63 %): temperature 6–30 s, humidity 6–15 s; the middle of each range. */
    tauTemperatureS: 18,
    tauHumidityS: 10,
} as const;

/** MQ-2 datasheet (Zhengzhou Winsen): LPG/propane range 300–10 000 ppm. */
export const MQ2 = {
    rangePpm: [300, 10_000] as const,
    /** Firmware board_config.h: MQ2_WARMUP_MS. */
    warmUpMs: 30_000,
    /** ASSUMPTION: 10 s response (the datasheet gives none). */
    tauS: 10,
    noiseSigmaPercentLel: 0.2,
    noiseLimitPercentLel: 0.6,
} as const;

/** Highest %LEL an MQ-2 can report: the top of its range (10 000 ppm ≈ 52.6 % LEL). */
export const mq2MaxPercentLel = (): number => (MQ2.rangePpm[1] / lelPpm()) * 100;

/** Firmware board_config.h: FLAME_DEBOUNCE_MS (the sample period of 2 s dominates). */
export const FLAME_DEBOUNCE_MS = 250;
/** Firmware board_config.h: SENSOR_INTERVAL_MS. */
export const SENSOR_SAMPLE_MS = 2_000;

// ── Garden (irrigation manager) ─────────────────────────────────────────────

/**
 * Loam, Rawls, Brakensiek & Saxton (1982), mean values: total porosity 0.463,
 * water held at −33 kPa (field capacity) 0.270, at −1500 kPa (wilting point)
 * 0.117 m³/m³ (inside FAO-56 Table 19 for loam).
 */
export const SOIL = {
    saturation: 0.463,
    fieldCapacity: 0.270,
    wiltingPoint: 0.117,
    /** FAO-56 Table 22: shallow vegetables root in 0.3–0.5 m; ASSUMPTION 0.3 m (a garden bed). */
    rootDepthM: 0.3,
    /** FAO-56 Table 12: small vegetables at mid-season Kc ≈ 1.0. */
    cropCoefficient: 1.0,
    /** ASSUMPTION: water above field capacity drains with τ = 12 h (FAO-56 takes it within the day). */
    drainageTauH: 12,
    /** ASSUMPTION: the bed watered by the pump. */
    gardenAreaM2: 2,
    /** ASSUMPTION: calibration spread of capacitive probes, ±2 points of the normalized scale. */
    sensorOffsetLimit: 2,
    sensorNoiseSigma: 0.3,
} as const;

/** Total available water of the root zone, mm (FAO-56 eq. 82). */
export const totalAvailableWaterMm = (): number =>
    1000 * (SOIL.fieldCapacity - SOIL.wiltingPoint) * SOIL.rootDepthM;
/** Normalized reading (0–100) of a probe calibrated dry = 0, saturated = 100. */
export const soilPercent = (theta: number): number => (100 * theta) / SOIL.saturation;
export const soilTheta = (percent: number): number => (percent / 100) * SOIL.saturation;

export const PUMP = {
    /** ASSUMPTION: a small 12 V pump, 2 L/min. */
    litresPerMinute: 2,
} as const;

export const TANK = {
    /** ASSUMPTION: a 100 L tank, no automatic refill. */
    capacityL: 100,
    /**
     * "low" = not enough water for one default cycle of the catalog
     * (default_cycle_duration_seconds 300 s × 2 L/min = 10 L = 10 %): the
     * firmware only waters when water is "available". Hysteresis 2 points.
     */
    lowPercent: 10,
    /** ASSUMPTION: "empty" when the pump intake is about to draw air. */
    emptyPercent: 2,
    hysteresisPercent: 2,
    sensorNoiseSigma: 0.3,
} as const;

// ── Rain (roof controller, garden) ──────────────────────────────────────────

export const RAIN = {
    /**
     * Rain rate while it rains: 3 mm/h, the value of the Gateway's mock
     * weather ("raining", forecast.ts), "moderate rain" 2.5–7.6 mm/h (AMS
     * Glossary of Meteorology).
     */
    rateMmH: 3,
    /** ASSUMPTION (hardware open question): wet for 10 s → rain; dry for 10 min → rain stopped. */
    wetDebounceMs: 10_000,
    dryDebounceMs: 10 * 60_000,
} as const;

// ── Wi-Fi ──────────────────────────────────────────────────────────────────

/** ITU-R P.1238, residential, 2.4 GHz: N = 28, floor loss 4n dB. */
export const WIFI = {
    frequencyMhz: 2437,
    powerLossCoefficient: 28,
    floorLossDbPerFloor: 4,
    /** ASSUMPTION: router EIRP 20 dBm (the 2.4 GHz limit). */
    transmitDbm: 20,
    /** ASSUMPTION: devices 4–20 m from the router, 30 % one floor away. */
    distanceM: [4, 20] as const,
    otherFloorShare: 0.3,
    /** ASSUMPTION: people moving around make it fluctuate (σ 1.5 dB). */
    fadingSigmaDb: 1.5,
    fadingLimitDb: 4,
} as const;

// ── Virtual firmware: hazard ───────────────────────────────────────────────

export const HAZARD_LIMITS = {
    /** EN 50194-1 domestic gas alarms: typically 10–20 % LEL; warning at 10, alarm at 20. */
    gasWarningPercentLel: 10,
    gasAlarmPercentLel: 20,
    /** ASSUMPTION: a band clears 2 points below its threshold, so noise cannot make it chatter. */
    gasHysteresisPercentLel: 2,
    /**
     * 50 °C (EN 54-5 class A1 maximum application temperature, also the top of
     * the DHT11 range) − 2 °C (DHT11 accuracy) − 8.3 °C/min × 30 s (largest
     * DHT11 lag at the rate-of-rise criterion) ≈ 43.9 → 43 °C, rounded down to
     * the DHT11 resolution.
     */
    heatWarningC: 43,
    heatHysteresisC: 1,
    /** UL 521 / FM 3210 rate-of-rise: 8.3 °C (15 °F) per minute; DHT11 steps are 1 °C, so ≥ 8 °C within 60 s. */
    heatRiseC: 8,
    heatRiseWindowMs: 60_000,
    /**
     * The DHT11 tops out at 90 %RH; held there for 10 minutes the air is near
     * condensation, which the MQ-2 datasheet warns reduces its sensitivity.
     */
    humidityWarning: 90,
    humiditySustainMs: 10 * 60_000,
} as const;
