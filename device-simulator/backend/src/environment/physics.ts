/**
 * Physical relations the environment model is built from (each with its
 * source in docs/architecture/simulator-models.md). Pure functions.
 */

/** Saturation vapour pressure e°(T) in kPa, FAO-56 eq. 11 (Tetens form). */
export function saturationVapourPressure(temperatureC: number): number {
    return 0.6108 * Math.exp((17.27 * temperatureC) / (temperatureC + 237.3));
}

/** Actual vapour pressure (kPa) of air at [temperatureC] and [humidity] % (FAO-56 eq. 19 inverted). */
export function vapourPressure(temperatureC: number, humidity: number): number {
    return (humidity / 100) * saturationVapourPressure(temperatureC);
}

/** Relative humidity (%) of air holding vapour at [pressureKpa], capped at saturation. */
export function relativeHumidity(pressureKpa: number, temperatureC: number): number {
    return Math.min(100, Math.max(0, (100 * pressureKpa) / saturationVapourPressure(temperatureC)));
}

/**
 * Well-mixed room model (AIHA, "Mathematical Models for Estimating
 * Occupational Exposure to Chemicals", 2nd ed. 2009; evaluated by Arnold,
 * Shao & Ramachandran, J Occup Environ Hyg 14(6), 2017): a volume V with
 * clean air changed Q = ACH·V per hour and a constant source G tends to
 * C∞ = G/Q along C(t) = C∞ + (C0 − C∞)·e^(−ACH·t). Exact for any step, so the
 * result does not depend on how often it is evaluated.
 *
 * @param current concentration now (any unit)
 * @param steady  C∞ = G/Q in the same unit (0 when the source is off)
 */
export function wellMixedStep(current: number, steady: number, airChangesPerHour: number, hours: number): number {
    if (hours <= 0) return current;
    return steady + (current - steady) * Math.exp(-airChangesPerHour * hours);
}

/** Hours until a well-mixed box starting at [from] reaches [target] (Infinity if never). */
export function wellMixedTimeTo(from: number, target: number, steady: number, airChangesPerHour: number): number {
    if (from === target) return 0;
    const ratio = (target - steady) / (from - steady);
    if (!(ratio > 0 && ratio < 1)) return Number.POSITIVE_INFINITY;
    return -Math.log(ratio) / airChangesPerHour;
}

/** First-order sensor lag: the reading moves toward the true value with time constant τ. */
export function firstOrderLag(reading: number, truth: number, dtSeconds: number, tauSeconds: number): number {
    if (dtSeconds <= 0) return reading;
    return truth + (reading - truth) * Math.exp(-dtSeconds / tauSeconds);
}

/**
 * Indoor path loss (dB) of ITU-R P.1238: L = 20·log10(f) + N·log10(d) + Lf(n) − 28,
 * f in MHz, d in metres, Lf the loss of n floors.
 */
export function indoorPathLoss(frequencyMhz: number, distanceM: number, powerLossCoefficient: number, floorLossDb: number): number {
    return 20 * Math.log10(frequencyMhz) + powerLossCoefficient * Math.log10(Math.max(1, distanceM)) + floorLossDb - 28;
}

/**
 * Volumetric flow through a sharp orifice (m³/s): Q = Cd·A·√(2ΔP/ρ). Used to
 * size a leak from a cracked hose (docs: gas scenarios).
 */
export function orificeFlow(diameterM: number, pressurePa: number, densityKgM3: number, dischargeCoefficient = 0.6): number {
    const area = Math.PI * (diameterM / 2) ** 2;
    return dischargeCoefficient * area * Math.sqrt((2 * pressurePa) / densityKgM3);
}

// ── Cheap deterministic noise ──────────────────────────────────────────────

/** 32-bit FNV-1a with a final avalanche (fmix32 of MurmurHash3). */
export function hash32(text: string): number {
    let hash = 0x811c9dc5;
    for (let index = 0; index < text.length; index += 1) {
        hash ^= text.charCodeAt(index);
        hash = Math.imul(hash, 0x01000193);
    }
    hash ^= hash >>> 16;
    hash = Math.imul(hash, 0x85ebca6b);
    hash ^= hash >>> 13;
    hash = Math.imul(hash, 0xc2b2ae35);
    hash ^= hash >>> 16;
    return hash >>> 0;
}

/** Uniform in [0, 1) from a seed and a key: the same inputs always give the same number. */
export function unit(seed: string, key: string): number {
    return hash32(`${seed}|${key}`) / 0x1_0000_0000;
}

/** Standard normal (Box–Muller) from two deterministic uniforms. */
export function gaussian(seed: string, key: string): number {
    const u1 = Math.max(1e-12, unit(seed, `${key}:a`));
    const u2 = unit(seed, `${key}:b`);
    return Math.sqrt(-2 * Math.log(u1)) * Math.cos(2 * Math.PI * u2);
}

/** Normal noise with σ = [sigma], cut at ±[limit] so a sensor never leaves its datasheet tolerance. */
export function boundedNoise(seed: string, key: string, sigma: number, limit: number): number {
    return Math.max(-limit, Math.min(limit, gaussian(seed, key) * sigma));
}

/** Rounds to a multiple of [step] without binary noise (10.2, not 10.200000000000001). */
export const roundTo = (value: number, step: number): number => {
    const decimals = Math.max(0, Math.ceil(-Math.log10(step) - 1e-9));
    return Number((Math.round(value / step) * step).toFixed(decimals));
};
export const clamp = (value: number, minimum: number, maximum: number): number =>
    Math.min(maximum, Math.max(minimum, value));
