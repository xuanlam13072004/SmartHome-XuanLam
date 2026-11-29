import { env } from '../config/env';
import { apiGateway } from '../infrastructure/api-gateway/client';
import { accessTokenFor } from '../security/user-session';
import { CLIMATE_STATIONS, type ClimateRegion } from './climate-data';
import { unit } from './physics';

/**
 * Rain at a virtual user's home, read from the Gateway as that user's app
 * reads it (GET /weather): the Admin Console's "Thời tiết giả lập" for the
 * account, the province or everywhere, or the live forecast of its area. The
 * Simulator follows only the rain from it; temperature and humidity stay the
 * QCVN 02:2022 normals of the region (a mock "sunny" day is 31 °C in every
 * month, which would contradict the season).
 *
 * One request per account every SIM_WEATHER_POLL_SECONDS (2 min), only for
 * accounts with a rain sensor or a garden, at most SIM_WEATHER_CONCURRENCY at
 * a time and SIM_WEATHER_MAX_REQUESTS_PER_SECOND in all: with thousands of
 * accounts the period stretches (5 000 accounts at 5/s → every 17 min), so a
 * load test is not dominated by weather reads. A home without a location is
 * set to the region's province once, so the Gateway knows where the home is
 * (the app can show the same weather). An unknown answer (weather off, no
 * session) is asked again four times less often.
 */

interface Entry {
    raining: boolean | null;
    checkedAt: number;
    failures: number;
    inflight?: Promise<void>;
}

export interface WeatherReader {
    /** Rain now, or null when unknown (no Gateway weather, no session, off). */
    read(accountId: string, region: ClimateRegion): Promise<boolean | null>;
}

const MAX_BACKOFF_MS = 3_600_000;

export class WeatherFeed {
    private readonly entries = new Map<string, Entry>();
    private running = 0;
    private readonly waiting: Array<() => void> = [];

    constructor(
        private readonly pollMs: number,
        private readonly concurrency: number,
        private readonly reader: WeatherReader,
        private readonly maxPerSecond = Number.POSITIVE_INFINITY,
    ) {}

    /** The period of one account: the poll period, stretched so all accounts stay under the rate cap. */
    private period(entry: Entry): number {
        const base = Math.max(this.pollMs, (this.entries.size / this.maxPerSecond) * 1000);
        return Math.min(MAX_BACKOFF_MS, base * 2 ** entry.failures * (entry.raining === null && entry.checkedAt > 0 ? 4 : 1));
    }

    /** The last known rain at the account's home; refreshes it in the background when due. */
    rainingNow(accountId: string | undefined, region: ClimateRegion, nowMs = Date.now()): boolean | null {
        if (!accountId || this.pollMs <= 0) return null;
        let entry = this.entries.get(accountId);
        if (!entry) {
            // Spread the first reads of many accounts over one poll period.
            entry = { raining: null, checkedAt: nowMs - this.pollMs * unit(accountId, 'weather-phase'), failures: 0 };
            this.entries.set(accountId, entry);
        }
        if (!entry.inflight && nowMs - entry.checkedAt >= this.period(entry)) {
            const current = entry;
            current.inflight = this.refresh(accountId, region, current).finally(() => {
                current.inflight = undefined;
            });
        }
        return entry.raining;
    }

    /** Reads now (for a test or the Console), sharing a refresh in flight. */
    async refreshNow(accountId: string, region: ClimateRegion): Promise<boolean | null> {
        const entry = this.entries.get(accountId)
            ?? { raining: null, checkedAt: 0, failures: 0 };
        this.entries.set(accountId, entry);
        entry.inflight ??= this.refresh(accountId, region, entry).finally(() => {
            entry.inflight = undefined;
        });
        await entry.inflight;
        return entry.raining;
    }

    private async refresh(accountId: string, region: ClimateRegion, entry: Entry): Promise<void> {
        await this.acquire();
        try {
            entry.raining = await this.reader.read(accountId, region);
            entry.failures = 0;
        } catch {
            entry.failures = Math.min(entry.failures + 1, 10);
        } finally {
            entry.checkedAt = Date.now();
            this.release();
        }
    }

    private acquire(): Promise<void> {
        if (this.running < this.concurrency) {
            this.running += 1;
            return Promise.resolve();
        }
        return new Promise(resolve => this.waiting.push(() => {
            this.running += 1;
            resolve();
        }));
    }

    private release(): void {
        this.running -= 1;
        this.waiting.shift()?.();
    }
}

/** Reads through the Gateway as the virtual user; sets the home once when missing. */
export const gatewayWeatherReader = (): WeatherReader => {
    const homesAsked = new Set<string>();
    return {
        async read(accountId, region) {
            const token = await accessTokenFor(accountId);
            if (!token) return null;
            let weather = await apiGateway.weather(token);
            if (!weather.enabled) return null;
            if (!weather.location && !homesAsked.has(accountId)) {
                homesAsked.add(accountId);
                await apiGateway.setHomeProvince(token, CLIMATE_STATIONS[region].province);
                weather = await apiGateway.weather(token);
            }
            return weather.weather ? weather.weather.current.raining === true : null;
        },
    };
};

let feed: WeatherFeed | null = null;

export function getWeatherFeed(): WeatherFeed {
    feed ??= new WeatherFeed(
        env.SIM_WEATHER_POLL_SECONDS * 1000,
        env.SIM_WEATHER_CONCURRENCY,
        gatewayWeatherReader(),
        env.SIM_WEATHER_MAX_REQUESTS_PER_SECOND,
    );
    return feed;
}
