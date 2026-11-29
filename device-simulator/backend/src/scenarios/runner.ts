import crypto from 'node:crypto';
import type { ProductCatalog } from '../catalog/loader';
import type { DeviceState } from '../generation/telemetry-generator';
import type {
    ChartSeries,
    ScenarioAction,
    ScenarioCheck,
    ScenarioDefinition,
    ScenarioPlan,
    ScenarioView,
} from './catalog';

/**
 * One scenario running on one virtual device: it applies the steps at their
 * times, records what the firmware reports (each 2 s sample) and the events
 * it emits, and grades each check against the time the model predicted.
 * In memory only: a Simulator restart ends a running scenario.
 */

export interface ScenarioDevice {
    readonly mac: string;
    readonly product: ProductCatalog;
    applyScenarioAction(action: ScenarioAction): Promise<void>;
}

export type CheckStatus = 'pending' | 'passed' | 'failed';
export type RunStatus = 'running' | 'passed' | 'failed' | 'stopped';

interface CheckResult {
    check: ScenarioCheck;
    status: CheckStatus;
    at_seconds: number | null;
    note?: string;
}

export interface SystemVerification {
    checked_at: string;
    events_expected: number;
    events_found: number;
    missing: string[];
    latency_ms: { median: number | null; max: number | null };
    error?: string;
}

const MAX_POINTS = 2_000;
const STATUS_PROPERTIES: Array<[string, string]> = [
    ['hazard_controller', 'risk_level'],
    ['alarm_siren', 'audible_state'],
    ['irrigation_pump', 'pump_output_state'],
    ['water_level_measurement', 'water_availability'],
    ['rain_detection', 'rain_detected'],
    ['cover_controller', 'movement'],
];

export function readValue(state: DeviceState, product: ProductCatalog, capabilityId: string, propertyId: string): unknown {
    for (const instance of product.capability_instances) {
        if (instance.capability_id !== capabilityId) continue;
        const reported = state.instances[instance.instance_id]?.reported;
        if (reported && propertyId in reported) return reported[propertyId];
        const diagnostic = state.diagnostics[instance.instance_id];
        if (diagnostic && propertyId in diagnostic) return diagnostic[propertyId];
    }
    return undefined;
}

export class ScenarioRun {
    readonly id = crypto.randomUUID();
    readonly startedAt: number;
    private statusValue: RunStatus = 'running';
    private finishedAt: number | null = null;
    private readonly timers: NodeJS.Timeout[] = [];
    private readonly checks: CheckResult[];
    private readonly events: Array<ScenarioView['events'][number] & { event_id: string }> = [];
    private readonly points: Array<{ t: number; values: Record<string, unknown> }> = [];
    private readonly stepLog: Array<{ at_seconds: number; label: string; done: boolean; error?: string }>;
    private latestState: DeviceState | null = null;
    private verification: SystemVerification | null = null;

    constructor(
        readonly definition: ScenarioDefinition,
        readonly plan: ScenarioPlan,
        private readonly device: ScenarioDevice,
        private readonly onFinish: (run: ScenarioRun) => void,
        nowMs = Date.now(),
    ) {
        this.startedAt = nowMs;
        this.checks = plan.checks.map(check => ({ check, status: 'pending', at_seconds: null }));
        this.stepLog = plan.steps.map(step => ({ at_seconds: step.at_seconds, label: step.label, done: false }));
    }

    get status(): RunStatus {
        return this.statusValue;
    }

    get running(): boolean {
        return this.statusValue === 'running';
    }

    /** Ids of the device events emitted while it ran (for the Gateway check). */
    get eventIds(): string[] {
        return this.events.map(event => event.event_id);
    }

    start(): void {
        // Steps at 0 s run in order before the first sample; later ones on timers.
        const chain = async (index: number) => {
            const step = this.plan.steps[index];
            try {
                await this.device.applyScenarioAction(step.action);
                this.stepLog[index].done = true;
            } catch (error) {
                this.stepLog[index].error = error instanceof Error ? error.message : String(error);
            }
        };
        let immediate = Promise.resolve();
        this.plan.steps.forEach((step, index) => {
            if (step.at_seconds <= 0) {
                immediate = immediate.then(() => (this.running ? chain(index) : undefined));
                return;
            }
            const timer = setTimeout(() => {
                if (this.running) void chain(index);
            }, step.at_seconds * 1000);
            timer.unref();
            this.timers.push(timer);
        });
        const end = setTimeout(() => this.finish(), this.plan.duration_seconds * 1000);
        end.unref();
        this.timers.push(end);
        void immediate;
    }

    private elapsed(nowMs: number): number {
        return Math.max(0, (nowMs - this.startedAt) / 1000);
    }

    private view(nowMs: number): ScenarioView | null {
        const state = this.latestState;
        if (!state) return null;
        return {
            value: (capability, property) => readValue(state, this.device.product, capability, property),
            events: this.events,
            elapsedSeconds: this.elapsed(nowMs),
        };
    }

    /** A firmware sample: record it and grade the checks. */
    onSample(state: DeviceState, nowMs = Date.now()): void {
        if (!this.running) return;
        this.latestState = state;
        const t = Math.round(this.elapsed(nowMs) * 10) / 10;
        const values: Record<string, unknown> = {};
        for (const series of this.definition.chart) {
            values[seriesKey(series)] = readValue(state, this.device.product, series.capability, series.property);
        }
        for (const [capability, property] of STATUS_PROPERTIES) {
            const value = readValue(state, this.device.product, capability, property);
            if (value !== undefined) values[`${capability}.${property}`] = value;
        }
        const last = this.points.at(-1);
        if (!last || last.t !== t) {
            this.points.push({ t, values });
            if (this.points.length > MAX_POINTS) this.points.splice(0, this.points.length - MAX_POINTS);
        }
        this.grade(nowMs);
    }

    onEvent(eventName: string, data: Record<string, unknown>, eventId: string, nowMs = Date.now()): void {
        if (!this.running) return;
        this.events.push({ event_name: eventName, data, at_seconds: Math.round(this.elapsed(nowMs) * 10) / 10, event_id: eventId });
        this.grade(nowMs);
    }

    private grade(nowMs: number): void {
        const view = this.view(nowMs);
        if (!view) return;
        const elapsed = view.elapsedSeconds;
        for (const result of this.checks) {
            if (result.status !== 'pending') continue;
            const { check } = result;
            if (check.hold_from_seconds !== undefined) {
                if (elapsed < check.hold_from_seconds) continue;
                if (!check.test(view)) {
                    result.status = 'failed';
                    result.at_seconds = round1(elapsed);
                    result.note = 'Điều kiện bị vi phạm';
                } else if (elapsed >= check.deadline_seconds) {
                    result.status = 'passed';
                    result.at_seconds = round1(elapsed);
                }
                continue;
            }
            if (check.test(view)) {
                result.status = 'passed';
                result.at_seconds = round1(elapsed);
            } else if (elapsed > check.deadline_seconds) {
                result.status = 'failed';
                result.note = 'Không đạt trước hạn';
            }
        }
        if (this.checks.every(result => result.status !== 'pending') && elapsed >= this.plan.duration_seconds) {
            this.finish(nowMs);
        }
    }

    /** Ends the scenario (time up, stopped by the Console, or the device went away). */
    finish(nowMs = Date.now(), stopped = false): void {
        if (!this.running) return;
        for (const timer of this.timers) clearTimeout(timer);
        const elapsed = this.elapsed(nowMs);
        for (const result of this.checks) {
            if (result.status !== 'pending') continue;
            if (stopped && elapsed < result.check.deadline_seconds) {
                result.note = 'Kịch bản dừng trước hạn';
                continue;
            }
            if (result.check.hold_from_seconds !== undefined) {
                result.status = 'passed';
                result.at_seconds = round1(elapsed);
            } else {
                result.status = 'failed';
                result.note = 'Không đạt trước hạn';
            }
        }
        this.finishedAt = nowMs;
        this.statusValue = stopped ? 'stopped'
            : this.checks.every(result => result.status === 'passed') ? 'passed' : 'failed';
        this.onFinish(this);
    }

    setVerification(verification: SystemVerification): void {
        this.verification = verification;
    }

    summary(nowMs = Date.now()) {
        return {
            id: this.id,
            scenario_id: this.definition.id,
            title: this.definition.title,
            summary: this.definition.summary,
            basis: this.definition.basis,
            mac: this.device.mac,
            status: this.statusValue,
            started_at: new Date(this.startedAt).toISOString(),
            finished_at: this.finishedAt ? new Date(this.finishedAt).toISOString() : null,
            elapsed_seconds: round1(this.elapsed(this.finishedAt ?? nowMs)),
            duration_seconds: this.plan.duration_seconds,
            steps: this.stepLog,
            checks: this.checks.map(result => ({
                id: result.check.id,
                label: result.check.label,
                expected_seconds: result.check.expected_seconds,
                deadline_seconds: result.check.deadline_seconds,
                invariant: result.check.hold_from_seconds !== undefined,
                status: result.status,
                at_seconds: result.at_seconds,
                note: result.note ?? null,
            })),
            events: this.events.map(({ event_name, data, at_seconds }) => ({ event_name, data, at_seconds })),
            chart: this.definition.chart.map(series => ({ ...series, key: seriesKey(series) })),
            points: this.points,
            system: this.verification,
        };
    }
}

export const seriesKey = (series: ChartSeries) => `${series.capability}.${series.property}`;
const round1 = (value: number) => Math.round(value * 10) / 10;
