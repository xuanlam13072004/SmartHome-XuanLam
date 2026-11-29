import crypto from 'node:crypto';
import type { DeviceRuntime } from '../runtime/device-runtime';
import { findScenario, scenarioProductMatches } from './catalog';

/**
 * The same scenario on many devices of a run at once ("Kịch bản hàng loạt"),
 * started one after another over a spread, to test how the whole system
 * copes (for example 200 gas alarms in a minute). Each device grades its own
 * checks; the batch only counts them. In memory, one batch per run.
 */

interface Member {
    mac: string;
    runtime: DeviceRuntime;
    scenarioRunId: string | null;
    error: string | null;
}

export class ScenarioBatch {
    readonly id = crypto.randomUUID();
    readonly startedAt = Date.now();
    private readonly members: Member[];
    private readonly timers: NodeJS.Timeout[] = [];
    private stopped = false;

    constructor(
        readonly runId: string,
        readonly scenarioId: string,
        runtimes: DeviceRuntime[],
        readonly spreadSeconds: number,
    ) {
        this.members = runtimes.map(runtime => ({ mac: runtime.id, runtime, scenarioRunId: null, error: null }));
    }

    start(): void {
        const step = this.members.length > 1 ? (this.spreadSeconds * 1000) / (this.members.length - 1) : 0;
        this.members.forEach((member, index) => {
            const timer = setTimeout(() => {
                if (this.stopped) return;
                member.runtime.startScenario(this.scenarioId)
                    .then(summary => { member.scenarioRunId = summary.id; })
                    .catch(error => { member.error = error instanceof Error ? error.message : String(error); });
            }, Math.round(index * step));
            timer.unref();
            this.timers.push(timer);
        });
    }

    stop(): void {
        this.stopped = true;
        for (const timer of this.timers) clearTimeout(timer);
        for (const member of this.members) {
            const status = member.runtime.scenarioStatus(false);
            if (status && status.id === member.scenarioRunId && status.status === 'running') member.runtime.stopScenario();
        }
    }

    summary() {
        const definition = findScenario(this.scenarioId);
        const counts = { waiting: 0, running: 0, passed: 0, failed: 0, stopped: 0, error: 0 };
        const checks = new Map<string, { label: string; passed: number; failed: number; pending: number; times: number[]; expected: number | null }>();
        const latencies: number[] = [];
        let eventsExpected = 0;
        let eventsFound = 0;
        const failures: Array<{ mac: string; check: string; note: string | null }> = [];
        for (const member of this.members) {
            if (member.error) { counts.error += 1; continue; }
            const status = member.runtime.scenarioStatus(false);
            if (!member.scenarioRunId || !status || status.id !== member.scenarioRunId) { counts.waiting += 1; continue; }
            counts[status.status] += 1;
            for (const check of status.checks) {
                const entry = checks.get(check.id) ?? { label: check.label, passed: 0, failed: 0, pending: 0, times: [], expected: check.expected_seconds };
                entry[check.status] += 1;
                if (check.status === 'passed' && check.at_seconds !== null && !check.invariant) entry.times.push(check.at_seconds);
                if (check.status === 'failed' && failures.length < 20) failures.push({ mac: member.mac, check: check.label, note: check.note });
                checks.set(check.id, entry);
            }
            if (status.system) {
                eventsExpected += status.system.events_expected;
                eventsFound += status.system.events_found;
                if (status.system.latency_ms.median !== null) latencies.push(status.system.latency_ms.median);
            }
        }
        latencies.sort((a, b) => a - b);
        return {
            id: this.id,
            run_id: this.runId,
            scenario_id: this.scenarioId,
            title: definition?.title ?? this.scenarioId,
            started_at: new Date(this.startedAt).toISOString(),
            spread_seconds: this.spreadSeconds,
            devices: this.members.length,
            stopped: this.stopped,
            counts,
            checks: [...checks.entries()].map(([id, entry]) => {
                const times = entry.times.sort((a, b) => a - b);
                return {
                    id,
                    label: entry.label,
                    expected_seconds: entry.expected,
                    passed: entry.passed,
                    failed: entry.failed,
                    pending: entry.pending,
                    median_seconds: times.length ? times[Math.floor(times.length / 2)] : null,
                    max_seconds: times.length ? times[times.length - 1] : null,
                };
            }),
            system: {
                events_expected: eventsExpected,
                events_found: eventsFound,
                median_latency_ms: latencies.length ? latencies[Math.floor(latencies.length / 2)] : null,
            },
            failures,
        };
    }
}

const batches = new Map<string, ScenarioBatch>();

export function startScenarioBatch(runId: string, scenarioId: string, runtimes: DeviceRuntime[], count: number, spreadSeconds: number): ScenarioBatch {
    const definition = findScenario(scenarioId);
    if (!definition) throw new Error('Unknown scenario');
    const eligible = runtimes.filter(runtime => scenarioProductMatches(definition, runtime.environmentKind));
    if (eligible.length === 0) throw new Error('No running device of this run fits the scenario');
    batches.get(runId)?.stop();
    const batch = new ScenarioBatch(runId, scenarioId, eligible.slice(0, count), spreadSeconds);
    batches.set(runId, batch);
    batch.start();
    return batch;
}

export const scenarioBatchOf = (runId: string): ScenarioBatch | undefined => batches.get(runId);
