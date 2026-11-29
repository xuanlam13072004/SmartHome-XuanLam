import { CLIMATE_STATIONS, type ClimateRegion } from './climate-data';

/**
 * Outdoor climate of a region at an instant, from the QCVN 02:2022/BXD normals
 * (climate-data.ts), and the reference evapotranspiration of FAO-56. Pure
 * functions of (region, time): two devices of a region at the same instant
 * see the same weather, and a test can replay any instant.
 *
 * - Temperature: the hourly shape of A.8 for the current month, shifted so its
 *   daily mean equals the month's mean of A.2 (the two tables of the standard
 *   come from different series and differ by up to 1.2 °C; A.2 is the monthly
 *   reference, A.8 only gives the shape of the day).
 * - Humidity: the same with A.13 and A.10.
 * - Hours are interpolated linearly; for the 12 hours on each side of a
 *   month change the two months are blended, so midnight of the 1st has no
 *   step (a 3–4 °C jump in winter otherwise).
 */

/** Vietnam time is a fixed UTC+7 (no daylight saving). */
export const VIETNAM_OFFSET_MS = 7 * 3_600_000;
const HOUR_MS = 3_600_000;
const DAY_MS = 24 * HOUR_MS;
const BLEND_MS = 12 * HOUR_MS;

export interface LocalTime {
    year: number;
    /** 0…11 */
    month: number;
    day: number;
    /** Fractional hour of the day, 0 ≤ h < 24. */
    hour: number;
    dayOfYear: number;
}

export function localTime(nowMs: number): LocalTime {
    const local = new Date(nowMs + VIETNAM_OFFSET_MS);
    const year = local.getUTCFullYear();
    const startOfYear = Date.UTC(year, 0, 1);
    const startOfDay = Date.UTC(year, local.getUTCMonth(), local.getUTCDate());
    return {
        year,
        month: local.getUTCMonth(),
        day: local.getUTCDate(),
        hour: (local.getTime() - startOfDay) / HOUR_MS,
        dayOfYear: Math.floor((startOfDay - startOfYear) / DAY_MS) + 1,
    };
}

const average = (values: number[]) => values.reduce((sum, value) => sum + value, 0) / values.length;

/** Value of an hourly table (rows = hours 1…24) at a fractional hour, for one month. */
function hourly(table: number[][], month: number, hour: number): number {
    // Row r holds hour r+1; hour 0 (midnight) is row 23 (hour 24).
    const at = (h: number) => table[((h + 23) % 24 + 24) % 24][month];
    const lower = Math.floor(hour);
    const fraction = hour - lower;
    return at(lower) * (1 - fraction) + at(lower + 1) * fraction;
}

const shiftCache = new Map<string, number>();
/** Mean of an hourly column minus the monthly reference (cached). */
function shift(region: ClimateRegion, kind: 'temperature' | 'humidity', month: number): number {
    const key = `${region}:${kind}:${month}`;
    let value = shiftCache.get(key);
    if (value === undefined) {
        const station = CLIMATE_STATIONS[region];
        const table = kind === 'temperature' ? station.hourlyTemperature : station.hourlyHumidity;
        const reference = kind === 'temperature' ? station.monthly.mean[month] : station.monthly.humidity[month];
        value = average(table.map(row => row[month])) - reference;
        shiftCache.set(key, value);
    }
    return value;
}

function monthValue(region: ClimateRegion, month: number, hour: number) {
    const station = CLIMATE_STATIONS[region];
    return {
        temperature: hourly(station.hourlyTemperature, month, hour) - shift(region, 'temperature', month),
        humidity: hourly(station.hourlyHumidity, month, hour) - shift(region, 'humidity', month),
    };
}

/**
 * Weight of each month at [nowMs]: the current month alone, except within
 * 12 hours of a month change, where it fades linearly into the other one.
 */
function monthWeights(nowMs: number): Array<{ month: number; weight: number }> {
    const time = localTime(nowMs);
    const monthStart = Date.UTC(time.year, time.month, 1) - VIETNAM_OFFSET_MS;
    const nextStart = Date.UTC(time.year, time.month + 1, 1) - VIETNAM_OFFSET_MS;
    const sinceStart = nowMs - monthStart;
    const untilNext = nextStart - nowMs;
    if (sinceStart < BLEND_MS) {
        const weight = 0.5 + sinceStart / (2 * BLEND_MS);
        return [{ month: time.month, weight }, { month: (time.month + 11) % 12, weight: 1 - weight }];
    }
    if (untilNext < BLEND_MS) {
        const weight = 0.5 + untilNext / (2 * BLEND_MS);
        return [{ month: time.month, weight }, { month: (time.month + 1) % 12, weight: 1 - weight }];
    }
    return [{ month: time.month, weight: 1 }];
}

export interface OutdoorClimate {
    /** Air temperature, °C. */
    temperature: number;
    /** Relative humidity, %. */
    humidity: number;
}

export function outdoorClimate(region: ClimateRegion, nowMs: number): OutdoorClimate {
    const { hour } = localTime(nowMs);
    let temperature = 0;
    let humidity = 0;
    for (const { month, weight } of monthWeights(nowMs)) {
        const value = monthValue(region, month, hour);
        temperature += value.temperature * weight;
        humidity += value.humidity * weight;
    }
    return { temperature, humidity: Math.min(100, Math.max(0, humidity)) };
}

/** The month's mean daily maximum, minimum and mean (A.3, A.4, A.2), blended like the hours. */
export function dailyTemperatures(region: ClimateRegion, nowMs: number) {
    const monthly = CLIMATE_STATIONS[region].monthly;
    let max = 0;
    let min = 0;
    let mean = 0;
    for (const { month, weight } of monthWeights(nowMs)) {
        max += monthly.max[month] * weight;
        min += monthly.min[month] * weight;
        mean += monthly.mean[month] * weight;
    }
    return { max, min, mean };
}

/**
 * Extraterrestrial radiation Ra (MJ m⁻² day⁻¹) of FAO-56 (Allen et al. 1998),
 * equations 21–25, from the latitude and the day of the year.
 */
export function extraterrestrialRadiation(latitudeDegrees: number, dayOfYear: number): number {
    const gsc = 0.0820;
    const phi = (latitudeDegrees * Math.PI) / 180;
    const dr = 1 + 0.033 * Math.cos((2 * Math.PI * dayOfYear) / 365);
    const delta = 0.409 * Math.sin((2 * Math.PI * dayOfYear) / 365 - 1.39);
    const ws = Math.acos(Math.max(-1, Math.min(1, -Math.tan(phi) * Math.tan(delta))));
    return (24 * 60 / Math.PI) * gsc * dr
        * (ws * Math.sin(phi) * Math.sin(delta) + Math.cos(phi) * Math.cos(delta) * Math.sin(ws));
}

/**
 * Reference evapotranspiration ET0 (mm/day) by the Hargreaves equation, FAO-56
 * eq. 52: 0.0023 (Tmean + 17.8) (Tmax − Tmin)^0.5 · 0.408 Ra. FAO-56 gives it
 * for when only temperatures are known, which is the case of a normals table.
 */
export function referenceEvapotranspiration(region: ClimateRegion, nowMs: number): number {
    const { max, min, mean } = dailyTemperatures(region, nowMs);
    const ra = extraterrestrialRadiation(CLIMATE_STATIONS[region].latitude, localTime(nowMs).dayOfYear);
    return 0.0023 * (mean + 17.8) * Math.sqrt(Math.max(0, max - min)) * 0.408 * ra;
}

/** Daylight used to spread the daily ET over the day (local hours). */
export const DAYLIGHT = { from: 6, to: 18 } as const;

/**
 * Evapotranspiration rate (mm/h) at a local hour: the daily total spread as a
 * half sine over daylight (none at night), so the day's integral is the total.
 */
export function evapotranspirationRate(dailyMm: number, hour: number): number {
    if (hour <= DAYLIGHT.from || hour >= DAYLIGHT.to) return 0;
    const length = DAYLIGHT.to - DAYLIGHT.from;
    return dailyMm * (Math.PI / (2 * length)) * Math.sin((Math.PI * (hour - DAYLIGHT.from)) / length);
}

/**
 * Integral of evapotranspirationRate between two instants (mm), exact (the
 * half sine has a closed-form integral), so any step length gives the same
 * total.
 */
export function evapotranspirationBetween(dailyMm: number, fromMs: number, toMs: number): number {
    if (toMs <= fromMs) return 0;
    const length = DAYLIGHT.to - DAYLIGHT.from;
    const cumulative = (hour: number) => {
        const clamped = Math.min(DAYLIGHT.to, Math.max(DAYLIGHT.from, hour));
        return (dailyMm / 2) * (1 - Math.cos((Math.PI * (clamped - DAYLIGHT.from)) / length));
    };
    let total = 0;
    let cursor = fromMs;
    while (cursor < toMs) {
        const time = localTime(cursor);
        const dayEnd = cursor + (24 - time.hour) * HOUR_MS;
        const end = Math.min(toMs, dayEnd);
        const endHour = time.hour + (end - cursor) / HOUR_MS;
        total += cumulative(endHour) - cumulative(time.hour);
        cursor = end;
    }
    return total;
}
