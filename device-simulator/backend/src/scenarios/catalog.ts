import type { Interventions } from '../environment/home-model';
import {
    DHT11,
    detachedHoseLitresPerMinute,
    FIRE,
    HAZARD_LIMITS,
    KITCHEN,
    lelPpm,
    MQ2,
    PUMP,
    RAIN,
    TANK,
    unlitBurnerLitresPerMinute,
} from '../environment/parameters';
import { wellMixedStep, wellMixedTimeTo } from '../environment/physics';

/**
 * Device test scenarios ("Kịch bản thiết bị"): a timeline of physical causes
 * (a leak, a flame, rain…) applied to one virtual device, and the reactions
 * its firmware must show, each with the time the model predicts. The
 * predictions come from the same equations as the model (parameters.ts), so
 * a check that fails points at the firmware logic or the pipeline, not at
 * chance. docs/architecture/simulator-models.md lists them with their basis.
 */

export type ScenarioProduct = 'hazard' | 'irrigation' | 'roof' | 'any';

export type ScenarioAction =
    | { type: 'intervene'; changes: Partial<Record<keyof Interventions, unknown>> }
    | { type: 'soil'; percent: number }
    | { type: 'tank'; percent: number }
    | { type: 'reboot' }
    | { type: 'mode'; mode: 'automatic' | 'manual' }
    | { type: 'pump'; action: 'start' | 'stop' }
    | { type: 'roof_open' };

export interface ScenarioStep {
    at_seconds: number;
    label: string;
    action: ScenarioAction;
}

/** What a check can see: the device's reported values and the events since the start. */
export interface ScenarioView {
    value(capabilityId: string, propertyId: string): unknown;
    events: Array<{ event_name: string; data: Record<string, unknown>; at_seconds: number }>;
    elapsedSeconds: number;
}

export interface ScenarioCheck {
    id: string;
    label: string;
    /** When the model expects it (null: an invariant over a window). */
    expected_seconds: number | null;
    /** Not satisfied by then → failed. */
    deadline_seconds: number;
    /** Invariant from this time to the deadline (fails at the first violation). */
    hold_from_seconds?: number;
    test: (view: ScenarioView) => boolean;
}

export interface ScenarioPlan {
    steps: ScenarioStep[];
    checks: ScenarioCheck[];
    duration_seconds: number;
}

/** What the plan of a device may depend on (its sensor offsets, the weather of the moment). */
export interface ScenarioContext {
    kitchenTemperatureC: number;
    kitchenHumidity: number;
    dhtOffsetC: number;
    dhtOffsetRh: number;
}

export const DEFAULT_CONTEXT: ScenarioContext = {
    kitchenTemperatureC: 26,
    kitchenHumidity: 70,
    dhtOffsetC: 0,
    dhtOffsetRh: 0,
};

export interface ChartSeries {
    capability: string;
    property: string;
    label: string;
    unit: string;
    thresholds?: Array<{ value: number; label: string }>;
}

export interface ScenarioDefinition {
    id: string;
    product: ScenarioProduct;
    title: string;
    summary: string;
    basis: string[];
    chart: ChartSeries[];
    plan: (context: ScenarioContext) => ScenarioPlan;
}

// ── Helpers ────────────────────────────────────────────────────────────────

const minutes = (value: number) => value * 60;
/** 1,5 (Vietnamese decimal comma, one decimal). */
const vn = (value: number) => value.toFixed(1).replace('.', ',');
/** A margin for a deadline: two firmware samples plus 15 % of the predicted time. */
const late = (expected: number, extra = 0) => Math.ceil(expected * 1.15 + 6 + extra);
const risk = (view: ScenarioView) => String(view.value('hazard_controller', 'risk_level'));
const eventSeen = (view: ScenarioView, name: string, data: Record<string, unknown> = {}) => view.events.some(event => (
    event.event_name === name && Object.entries(data).every(([key, value]) => event.data[key] === value)
));
const num = (view: ScenarioView, capability: string, property: string) => Number(view.value(capability, property));

const gasChart: ChartSeries = {
    capability: 'gas_measurement', property: 'gas_level', label: 'Khí gas (MQ-2)', unit: '% LEL',
    thresholds: [
        { value: HAZARD_LIMITS.gasWarningPercentLel, label: 'Cảnh báo 10% LEL' },
        { value: HAZARD_LIMITS.gasAlarmPercentLel, label: 'Báo động 20% LEL' },
    ],
};
const temperatureChart: ChartSeries = {
    capability: 'temperature_measurement', property: 'temperature', label: 'Nhiệt độ (DHT11)', unit: '°C',
    thresholds: [{ value: HAZARD_LIMITS.heatWarningC, label: 'Cảnh báo 43°C' }, { value: DHT11.temperatureRangeC[1], label: 'Trần đo DHT11 50°C' }],
};
const humidityChart: ChartSeries = {
    capability: 'humidity_measurement', property: 'humidity', label: 'Độ ẩm (DHT11)', unit: '%RH',
    thresholds: [{ value: HAZARD_LIMITS.humidityWarning, label: 'Trần đo DHT11 90%' }],
};
const soilChart: ChartSeries = {
    capability: 'soil_moisture_measurement', property: 'moisture_level', label: 'Độ ẩm đất', unit: '%',
    thresholds: [{ value: 45, label: 'Bắt đầu tưới 45%' }, { value: 50, label: 'Mục tiêu 50%' }],
};
const tankChart: ChartSeries = {
    capability: 'water_level_measurement', property: 'level_normalized', label: 'Mực nước bể', unit: '%',
    thresholds: [{ value: TANK.lowPercent, label: 'Sắp hết 10%' }, { value: TANK.emptyPercent, label: 'Cạn 2%' }],
};
const rssiChart: ChartSeries = {
    capability: 'system_diagnostics', property: 'wifi_rssi', label: 'Wi-Fi RSSI', unit: 'dBm',
    thresholds: [{ value: -67, label: 'Ngưỡng ổn định −67 dBm' }],
};

/**
 * Leak in the kitchen's sensor zone: predicted seconds to reach [percentLel]
 * from clean air (well-mixed box, plus the MQ-2's lag τ, which delays a
 * rising input by τ).
 */
function leakTimeTo(percentLel: number, litresPerMinute: number, ach: number): number {
    const steady = (((litresPerMinute * 60) / 1000) / (ach * KITCHEN.sensorZoneM3)) * 1_000_000;
    return wellMixedTimeTo(0, (percentLel / 100) * lelPpm(), steady, ach) * 3600 + MQ2.tauS;
}

/** %LEL after [seconds] of a leak from clean air. */
function leakLevelAfter(seconds: number, litresPerMinute: number, ach: number): number {
    const steady = (((litresPerMinute * 60) / 1000) / (ach * KITCHEN.sensorZoneM3)) * 1_000_000;
    return (wellMixedStep(0, steady, ach, seconds / 3600) / lelPpm()) * 100;
}

/** Seconds for a well-mixed box to decay from [fromLel] to [toLel] with the exhaust on (+ MQ-2 lag). */
function decayTime(fromLel: number, toLel: number): number {
    return wellMixedTimeTo(fromLel, toLel, 0, KITCHEN.airChangesPerHour.exhaust) * 3600 + MQ2.tauS;
}

function gasLeakScenario(id: string, title: string, litresPerMinute: number, leakSeconds: number, basisLeak: string): ScenarioDefinition {
    const closed = KITCHEN.airChangesPerHour.closed;
    const L = HAZARD_LIMITS;
    return {
        id,
        product: 'hazard',
        title,
        summary: `Gas rò ${vn(litresPerMinute)} L/phút vào bếp đóng kín (${vn(closed)} lần trao đổi khí/giờ); sau ${leakSeconds / 60} phút khóa van và bật quạt hút (${KITCHEN.airChangesPerHour.exhaust} lần/giờ).`,
        basis: [
            basisLeak,
            `Mô hình phòng trộn đều (AIHA 2009; Arnold và cộng sự 2017): C(t) = (G/Q)(1 − e^(−ACH·t)), vùng cảm biến ${KITCHEN.sensorZoneM3} m³ sát sàn (LPG nặng hơn không khí 1,45–2 lần).`,
            `LEL của LPG 1,9 % thể tích (butan, OSHA/NIOSH; propan 2,1 %); cảnh báo ${L.gasWarningPercentLel}% LEL, báo động ${L.gasAlarmPercentLel}% LEL (EN 50194-1: thường 10–20 % LEL).`,
            `MQ-2 trễ τ = ${MQ2.tauS} s (giả định); quạt hút ${KITCHEN.airChangesPerHour.exhaust} ACH theo ASHRAE 62.2.`,
        ],
        chart: [gasChart],
        plan: () => {
            const warn = leakTimeTo(L.gasWarningPercentLel, litresPerMinute, closed);
            const alarm = leakTimeTo(L.gasAlarmPercentLel, litresPerMinute, closed);
            const peak = leakLevelAfter(leakSeconds, litresPerMinute, closed);
            const alarmClear = leakSeconds + decayTime(peak, L.gasAlarmPercentLel - L.gasHysteresisPercentLel);
            const normal = leakSeconds + decayTime(peak, L.gasWarningPercentLel - L.gasHysteresisPercentLel);
            return {
                duration_seconds: Math.ceil(normal + 120),
                steps: [
                    { at_seconds: 0, label: `Rò rỉ ${vn(litresPerMinute)} L/phút, bếp đóng kín`, action: { type: 'intervene', changes: { gasLeakLitresPerMinute: litresPerMinute, ventilation: 'closed' } } },
                    { at_seconds: leakSeconds, label: 'Khóa van gas, bật quạt hút', action: { type: 'intervene', changes: { gasLeakLitresPerMinute: undefined, ventilation: 'exhaust' } } },
                    { at_seconds: Math.ceil(normal + 110), label: 'Tắt quạt hút', action: { type: 'intervene', changes: { ventilation: undefined } } },
                ],
                checks: [
                    {
                        id: 'warning', label: `"Cần chú ý" và sự kiện gas_threshold_crossed khi MQ-2 ≥ ${L.gasWarningPercentLel}% LEL`,
                        expected_seconds: Math.round(warn), deadline_seconds: late(warn),
                        test: view => ['warning', 'alarm'].includes(risk(view)) && eventSeen(view, 'gas_threshold_crossed'),
                    },
                    {
                        id: 'alarm', label: `Báo động ≥ ${L.gasAlarmPercentLel}% LEL: còi kêu, mở sự cố (incident_started, nguyên nhân gas)`,
                        expected_seconds: Math.round(alarm), deadline_seconds: late(alarm),
                        test: view => risk(view) === 'alarm'
                            && view.value('alarm_siren', 'audible_state') !== 'silent'
                            && eventSeen(view, 'incident_started', { cause: 'gas' }),
                    },
                    {
                        id: 'alarm_clear', label: `Khóa van + thông gió: hết báo động khi < ${L.gasAlarmPercentLel - L.gasHysteresisPercentLel}% LEL, còi tắt`,
                        expected_seconds: Math.round(alarmClear), deadline_seconds: late(alarmClear),
                        test: view => view.elapsedSeconds > leakSeconds && !['alarm', 'emergency'].includes(risk(view))
                            && view.value('alarm_siren', 'audible_state') !== 'sounding',
                    },
                    {
                        id: 'normal', label: `Về "An toàn" khi < ${L.gasWarningPercentLel - L.gasHysteresisPercentLel}% LEL`,
                        expected_seconds: Math.round(normal), deadline_seconds: late(normal),
                        test: view => view.elapsedSeconds > leakSeconds && risk(view) === 'normal',
                    },
                    {
                        id: 'latched', label: 'Sự cố vẫn mở đến khi người dùng kết thúc (không tự đóng)',
                        expected_seconds: null, hold_from_seconds: Math.ceil(alarm) + 30, deadline_seconds: Math.ceil(normal + 100),
                        test: view => ['active', 'acknowledged'].includes(String(view.value('hazard_controller', 'incident_state'))),
                    },
                ],
            };
        },
    };
}

function heatRampScenario(): ScenarioDefinition {
    const rate = 2;
    const target = 47;
    const holdUntil = minutes(14);
    return {
        id: 'heat_slow',
        product: 'hazard',
        title: 'Bếp nóng bất thường, không có lửa (lên 47°C)',
        summary: `Không khí bếp nóng dần ${rate}°C/phút tới ${target}°C, giữ đến phút 14 rồi nguội ${FIRE.coolingCPerMin}°C/phút. Chỉ được "Cần chú ý", không báo động.`,
        basis: [
            `Ngưỡng ${HAZARD_LIMITS.heatWarningC}°C = 50°C (nhiệt độ ứng dụng tối đa của đầu báo nhiệt lớp A1, EN 54-5; cũng là trần đo của DHT11) − 2°C (sai số DHT11) − 8,3°C/phút × 30 s (độ trễ lớn nhất của DHT11).`,
            'Nhiệt và ẩm chỉ góp vào "Cần chú ý" (lựa chọn của dự án); báo động chỉ do gas/khói hoặc lửa.',
            `DHT11 trễ τ = ${DHT11.tauTemperatureS} s, sai số riêng của thiết bị cộng vào số đọc.`,
        ],
        chart: [temperatureChart],
        plan: context => {
            const trueAtWarning = HAZARD_LIMITS.heatWarningC - 0.5 - context.dhtOffsetC;
            const warn = Math.max(0, (trueAtWarning - context.kitchenTemperatureC) / rate) * 60 + DHT11.tauTemperatureS;
            const clearTrue = HAZARD_LIMITS.heatWarningC - HAZARD_LIMITS.heatHysteresisC - 0.5 - context.dhtOffsetC;
            const cool = holdUntil + Math.max(0, (target - clearTrue) / FIRE.coolingCPerMin) * 60 + DHT11.tauTemperatureS;
            return {
                duration_seconds: Math.ceil(cool + 90),
                steps: [
                    { at_seconds: 0, label: `Bếp nóng dần ${rate}°C/phút tới ${target}°C`, action: { type: 'intervene', changes: { kitchenTemperature: { target, ratePerMin: rate } } } },
                    { at_seconds: holdUntil, label: 'Mở cửa, bếp nguội dần', action: { type: 'intervene', changes: { kitchenTemperature: undefined } } },
                ],
                checks: [
                    {
                        id: 'warning', label: `"Cần chú ý" khi DHT11 đọc ≥ ${HAZARD_LIMITS.heatWarningC}°C`,
                        expected_seconds: Math.round(warn), deadline_seconds: late(warn, 20),
                        test: view => risk(view) === 'warning',
                    },
                    {
                        id: 'no_alarm', label: 'Không báo động, không mở sự cố (nhiệt chỉ là cảnh báo)',
                        expected_seconds: null, hold_from_seconds: 0, deadline_seconds: Math.ceil(cool + 60),
                        test: view => !['alarm', 'emergency'].includes(risk(view)) && !eventSeen(view, 'incident_started'),
                    },
                    {
                        id: 'normal', label: `Về "An toàn" khi nguội dưới ${HAZARD_LIMITS.heatWarningC - HAZARD_LIMITS.heatHysteresisC}°C`,
                        expected_seconds: Math.round(cool), deadline_seconds: late(cool, 20),
                        test: view => view.elapsedSeconds > holdUntil && risk(view) === 'normal',
                    },
                ],
            };
        },
    };
}

export const SCENARIOS: ScenarioDefinition[] = [
    gasLeakScenario(
        'gas_unlit_burner',
        'Quên khóa bếp gas (họng đốt mở, không có lửa)',
        unlitBurnerLitresPerMinute(),
        minutes(15),
        'Lưu lượng một họng đốt 2,5 kW không cháy: P / (LHV·ρ) = 2,5 kW / (46 MJ/kg · 2,2 kg/m³) ≈ 1,5 L/phút.',
    ),
    gasLeakScenario(
        'gas_hose_detached',
        'Tuột ống dẫn gas (rò lớn)',
        detachedHoseLitresPerMinute(),
        minutes(3),
        'Ống tuột: lưu lượng bị van điều áp giới hạn, giả định 1,5 kg/h ≈ 11 L/phút.',
    ),
    {
        id: 'kitchen_fire',
        product: 'hazard',
        title: 'Cháy chảo dầu (có lửa)',
        summary: `Có lửa 4 phút: cảm biến lửa phát hiện, khói làm MQ-2 tăng, không khí nóng ${FIRE.heatRateCPerMin}°C/phút; dập lửa và bật quạt hút ở phút 4.`,
        basis: [
            'Lửa → "Khẩn cấp" ngay (firmware: lửa được ưu tiên trước mọi cảm biến khác), chống dội 250 ms, lấy mẫu 2 s.',
            `Không khí nóng ${FIRE.heatRateCPerMin}°C/phút (giả định), nhanh hơn tiêu chí tăng nhiệt 8,3°C/phút của đầu báo nhiệt (UL 521 / FM 3210); DHT11 chạm trần 50°C.`,
            `Khói được MQ-2 thấy như gas ${FIRE.smokeEquivalentLitresPerMinute} L/phút (giả định); một kênh MQ-2: có lửa thì sự kiện là khói.`,
        ],
        chart: [temperatureChart, gasChart],
        plan: context => {
            const fireEnd = minutes(4);
            const capAt = Math.max(0, (DHT11.temperatureRangeC[1] - 0.5 - context.dhtOffsetC - context.kitchenTemperatureC) / FIRE.heatRateCPerMin) * 60 + DHT11.tauTemperatureS;
            return {
                duration_seconds: minutes(22),
                steps: [
                    { at_seconds: 0, label: 'Chảo dầu bốc cháy', action: { type: 'intervene', changes: { flame: true } } },
                    { at_seconds: fireEnd, label: 'Dập lửa, bật quạt hút', action: { type: 'intervene', changes: { flame: undefined, ventilation: 'exhaust' } } },
                    { at_seconds: minutes(21), label: 'Tắt quạt hút', action: { type: 'intervene', changes: { ventilation: undefined } } },
                ],
                checks: [
                    {
                        id: 'emergency', label: '"Khẩn cấp": flame_detected, còi kêu, incident_started (nguyên nhân lửa)',
                        expected_seconds: 2, deadline_seconds: 8,
                        test: view => risk(view) === 'emergency' && eventSeen(view, 'flame_detected')
                            && view.value('alarm_siren', 'audible_state') !== 'silent'
                            && view.events.some(event => event.event_name === 'incident_started'
                                && ['flame', 'multiple'].includes(String(event.data.cause))),
                    },
                    {
                        id: 'dht_cap', label: 'DHT11 chạm trần đo 50°C (không bao giờ báo hơn 50)',
                        expected_seconds: Math.round(capAt), deadline_seconds: Math.max(late(capAt, 20), fireEnd + 30),
                        test: view => num(view, 'temperature_measurement', 'temperature') === DHT11.temperatureRangeC[1],
                    },
                    {
                        id: 'no_overrange', label: 'Không giá trị nào vượt dải cảm biến (≤ 50°C, ≤ 52,6% LEL)',
                        expected_seconds: null, hold_from_seconds: 0, deadline_seconds: minutes(21),
                        test: view => num(view, 'temperature_measurement', 'temperature') <= DHT11.temperatureRangeC[1]
                            && num(view, 'gas_measurement', 'gas_level') <= 52.7,
                    },
                    {
                        id: 'after_fire', label: 'Hết lửa: rời "Khẩn cấp" (còn khói/nhiệt thì vẫn cảnh báo)',
                        expected_seconds: fireEnd + 2, deadline_seconds: fireEnd + 10,
                        test: view => view.elapsedSeconds >= fireEnd && risk(view) !== 'emergency',
                    },
                    {
                        id: 'normal', label: 'Về "An toàn" khi khói tan và bếp nguội',
                        expected_seconds: null, deadline_seconds: minutes(21),
                        test: view => view.elapsedSeconds > fireEnd && risk(view) === 'normal',
                    },
                ],
            };
        },
    },
    heatRampScenario(),
    {
        id: 'heat_rise_fast',
        product: 'hazard',
        title: 'Nhiệt tăng nhanh (12°C/phút, chưa thấy lửa)',
        summary: 'Không khí bếp tăng 12°C/phút trong 70 giây (thêm 14°C) rồi nguội. Quy tắc tăng nhiệt (≥ 8°C trong 60 s) phải báo "Cần chú ý".',
        basis: [
            `Tiêu chí tăng nhiệt 8,3°C/phút (15°F/phút) của đầu báo nhiệt (UL 521 / FM 3210); DHT11 bước 1°C nên dùng ≥ ${HAZARD_LIMITS.heatRiseC}°C trong 60 s.`,
            `DHT11 trễ τ = ${DHT11.tauTemperatureS} s nên số đọc chậm hơn không khí.`,
        ],
        chart: [temperatureChart],
        plan: context => ({
            duration_seconds: minutes(8),
            steps: [
                { at_seconds: 0, label: 'Nhiệt tăng 12°C/phút', action: { type: 'intervene', changes: { kitchenTemperature: { target: context.kitchenTemperatureC + 14, ratePerMin: 12 } } } },
                { at_seconds: 90, label: 'Nguồn nhiệt tắt, bếp nguội', action: { type: 'intervene', changes: { kitchenTemperature: undefined } } },
            ],
            checks: [
                {
                    id: 'rise', label: '"Cần chú ý" do nhiệt tăng ≥ 8°C trong 60 s',
                    expected_seconds: 55, deadline_seconds: 100,
                    test: view => risk(view) === 'warning',
                },
                {
                    id: 'no_alarm', label: 'Không báo động, không mở sự cố',
                    expected_seconds: null, hold_from_seconds: 0, deadline_seconds: minutes(7),
                    test: view => !['alarm', 'emergency'].includes(risk(view)) && !eventSeen(view, 'incident_started'),
                },
                {
                    id: 'normal', label: 'Về "An toàn" khi nhiệt thôi tăng và đã nguội',
                    expected_seconds: null, deadline_seconds: minutes(7),
                    test: view => view.elapsedSeconds > 150 && risk(view) === 'normal',
                },
            ],
        }),
    },
    {
        id: 'humid_nom',
        product: 'hazard',
        title: 'Nồm ẩm: độ ẩm bếp ≥ 90% kéo dài',
        summary: 'Không khí ẩm dần lên 97% (3%/phút) và giữ như vậy; DHT11 chạm trần 90% đủ 10 phút thì "Cần chú ý"; sau đó hết nồm, không khí khô dần.',
        basis: [
            'DHT11 đo tối đa 90 %RH; ở trần đo 10 phút nghĩa là không khí gần ngưng tụ, điều mà datasheet MQ-2 cảnh báo làm giảm độ nhạy.',
            'Thời gian 10 phút để bỏ qua hơi nước thoáng qua khi nấu (giả định).',
        ],
        chart: [humidityChart],
        plan: context => {
            const rate = 3;
            const peak = 97;
            // The reading reaches 90 when the air is at 90 − offset (rounding: −0.5), after the lag.
            const reach = Math.max(0, (HAZARD_LIMITS.humidityWarning - 0.5 - context.dhtOffsetRh - context.kitchenHumidity) / rate) * 60
                + DHT11.tauHumidityS * 2;
            const warn = reach + HAZARD_LIMITS.humiditySustainMs / 1000;
            const release = Math.ceil(Math.max(minutes(20), warn + 120));
            const dropBelow = release + Math.max(0, (peak - (HAZARD_LIMITS.humidityWarning - 0.5 - context.dhtOffsetRh)) / rate) * 60
                + DHT11.tauHumidityS * 2;
            return {
                duration_seconds: Math.ceil(dropBelow + 120),
                steps: [
                    { at_seconds: 0, label: `Nồm: không khí ẩm dần tới ${peak}%`, action: { type: 'intervene', changes: { kitchenHumidity: { target: peak, ratePerMin: rate } } } },
                    { at_seconds: release, label: 'Hết nồm, không khí khô dần', action: { type: 'intervene', changes: { kitchenHumidity: undefined } } },
                ],
                checks: [
                    {
                        id: 'no_early', label: 'Chưa cảnh báo trước khi đủ 10 phút ở 90%',
                        expected_seconds: null, hold_from_seconds: 0, deadline_seconds: Math.max(30, Math.floor(warn - 60)),
                        test: view => risk(view) === 'normal',
                    },
                    {
                        id: 'warning', label: '"Cần chú ý" sau 10 phút DHT11 đọc 90%',
                        expected_seconds: Math.round(warn), deadline_seconds: late(warn, 30),
                        test: view => risk(view) === 'warning',
                    },
                    {
                        id: 'normal', label: 'Hết cảnh báo khi độ ẩm giảm dưới 90%',
                        expected_seconds: Math.round(dropBelow), deadline_seconds: Math.ceil(dropBelow + 90),
                        test: view => view.elapsedSeconds > release && risk(view) === 'normal',
                    },
                ],
            };
        },
    },
    {
        id: 'dht_fault',
        product: 'hazard',
        title: 'Cảm biến DHT11 hỏng',
        summary: 'DHT11 không trả số liệu trong 2 phút rồi được thay. Firmware giữ giá trị cuối và báo "Cảm biến gặp lỗi".',
        basis: ['Firmware thật: đọc DHT ra NaN → dhtHealthy = false → SensorFault; nhiệt độ/độ ẩm giữ giá trị hợp lệ cuối cùng.'],
        chart: [temperatureChart],
        plan: () => ({
            duration_seconds: minutes(3),
            steps: [
                { at_seconds: 0, label: 'DHT11 hỏng', action: { type: 'intervene', changes: { dhtFault: true } } },
                { at_seconds: 120, label: 'Thay DHT11', action: { type: 'intervene', changes: { dhtFault: undefined } } },
            ],
            checks: [
                { id: 'fault', label: '"Cảm biến gặp lỗi" (sensor_fault)', expected_seconds: 2, deadline_seconds: 8, test: view => risk(view) === 'sensor_fault' },
                { id: 'recover', label: 'Thay xong: về "An toàn"', expected_seconds: 122, deadline_seconds: 130, test: view => view.elapsedSeconds >= 120 && risk(view) === 'normal' },
            ],
        }),
    },
    {
        id: 'mq2_fault',
        product: 'hazard',
        title: 'Cảm biến MQ-2 lỗi',
        summary: 'MQ-2 báo lỗi trong 2 phút rồi trở lại.',
        basis: ['calibration_state = fault → "Cảm biến gặp lỗi" (firmware: MQ-2 chưa sẵn sàng → SensorFault).'],
        chart: [gasChart],
        plan: () => ({
            duration_seconds: minutes(3),
            steps: [
                { at_seconds: 0, label: 'MQ-2 lỗi', action: { type: 'intervene', changes: { mq2Fault: true } } },
                { at_seconds: 120, label: 'MQ-2 hoạt động lại', action: { type: 'intervene', changes: { mq2Fault: undefined } } },
            ],
            checks: [
                {
                    id: 'fault', label: 'calibration_state = fault và "Cảm biến gặp lỗi"', expected_seconds: 2, deadline_seconds: 8,
                    test: view => view.value('gas_measurement', 'calibration_state') === 'fault' && risk(view) === 'sensor_fault',
                },
                {
                    id: 'recover', label: 'Trở lại: ready và "An toàn"', expected_seconds: 122, deadline_seconds: 130,
                    test: view => view.elapsedSeconds >= 120 && view.value('gas_measurement', 'calibration_state') === 'ready' && risk(view) === 'normal',
                },
            ],
        }),
    },
    {
        id: 'power_cycle',
        product: 'hazard',
        title: 'Mất điện rồi có điện lại (khởi động lại)',
        summary: `Thiết bị khởi động lại: MQ-2 cần ${MQ2.warmUpMs / 1000} s làm nóng, trong lúc đó firmware báo "Cảm biến gặp lỗi".`,
        basis: ['Firmware board_config.h: MQ2_WARMUP_MS = 30 000; trong lúc làm nóng mq2Ready = false → SensorFault.'],
        chart: [gasChart],
        plan: () => ({
            duration_seconds: 75,
            steps: [{ at_seconds: 0, label: 'Khởi động lại', action: { type: 'reboot' } }],
            checks: [
                {
                    id: 'warming', label: 'MQ-2 "warming_up", mức nguy hiểm sensor_fault, uptime về 0',
                    expected_seconds: 2, deadline_seconds: 8,
                    test: view => view.value('gas_measurement', 'calibration_state') === 'warming_up'
                        && risk(view) === 'sensor_fault' && num(view, 'system_diagnostics', 'uptime') < 30,
                },
                {
                    id: 'ready', label: `Sau ${MQ2.warmUpMs / 1000} s: ready và "An toàn"`,
                    expected_seconds: MQ2.warmUpMs / 1000 + 2, deadline_seconds: MQ2.warmUpMs / 1000 + 10,
                    test: view => view.elapsedSeconds >= MQ2.warmUpMs / 1000 && view.value('gas_measurement', 'calibration_state') === 'ready' && risk(view) === 'normal',
                },
            ],
        }),
    },
    {
        id: 'soil_dry_auto',
        product: 'irrigation',
        title: 'Đất khô → tự tưới (chế độ tự động)',
        summary: `Chế độ tự động, đất ở 43% (dưới ngưỡng 45% = mục tiêu 50 − trễ 5 của catalog). Bơm ${PUMP.litresPerMinute} L/phút tưới một chu kỳ mặc định 300 s.`,
        basis: [
            'Ngưỡng catalog: target_moisture 50, moisture_hysteresis 5 → bắt đầu ≤ 45%, dừng ≥ 50% hoặc hết chu kỳ 300 s.',
            'Thang đo độ ẩm = θ/θs của đất thịt (Rawls 1982): 45% ≈ đã cạn 40% lượng nước hữu hiệu (p của FAO-56 cho rau: 0,30–0,45).',
            `Bơm ${PUMP.litresPerMinute} L/phút trên luống 2 m² = 1 mm/phút; tầng rễ 0,3 m → +0,72 điểm/phút.`,
        ],
        chart: [soilChart, tankChart],
        plan: () => {
            let startLevel: number | null = null;
            return {
            duration_seconds: minutes(8),
            steps: [
                { at_seconds: 0, label: 'Chế độ tự động', action: { type: 'mode', mode: 'automatic' } },
                { at_seconds: 0, label: 'Điều kiện đầu: đất 43%', action: { type: 'soil', percent: 43 } },
            ],
            checks: [
                {
                    id: 'start', label: 'Tự bật bơm (watering_started, nguồn automatic)', expected_seconds: 2, deadline_seconds: 20,
                    test: view => eventSeen(view, 'watering_started', { source: 'automatic' }),
                },
                {
                    id: 'rising', label: 'Độ ẩm đất tăng ≥ 1,5 điểm khi bơm chạy (dự kiến 0,72 điểm/phút)',
                    expected_seconds: 125, deadline_seconds: 200,
                    test: view => {
                        const value = num(view, 'soil_moisture_measurement', 'moisture_level');
                        if (view.elapsedSeconds < 1) return false;
                        startLevel ??= value;
                        return value - startLevel >= 1.5;
                    },
                },
                {
                    id: 'stop', label: 'Dừng sau chu kỳ 300 s (watering_stopped)', expected_seconds: 302, deadline_seconds: 320,
                    test: view => eventSeen(view, 'watering_stopped') && view.value('irrigation_pump', 'pump_output_state') === 'stopped',
                },
                {
                    id: 'no_restart', label: 'Không tưới lại (đất ≈ 46,6% > 45%)',
                    expected_seconds: null, hold_from_seconds: 330, deadline_seconds: minutes(7) + 30,
                    test: view => view.value('irrigation_pump', 'pump_output_state') === 'stopped',
                },
            ],
            };
        },
    },
    {
        id: 'tank_runs_low',
        product: 'irrigation',
        title: 'Bể sắp cạn khi đang tưới',
        summary: `Bể còn 14%, bấm tưới tại chỗ. Bơm hút ${PUMP.litresPerMinute} L/phút của bể 100 L (2%/phút); dưới 10% (không đủ một chu kỳ) bơm phải dừng.`,
        basis: [
            `"Sắp hết" = dưới ${TANK.lowPercent}%: không đủ nước cho một chu kỳ mặc định (300 s × 2 L/phút = 10 L); firmware chỉ tưới khi nước "available".`,
            'Bể 100 L, bơm 2 L/phút: giả định phần cứng.',
        ],
        chart: [tankChart],
        plan: () => {
            const expected = ((14 - TANK.lowPercent) / 100 * TANK.capacityL / PUMP.litresPerMinute) * 60;
            return {
                duration_seconds: minutes(4),
                steps: [
                    { at_seconds: 0, label: 'Điều kiện đầu: bể 14%', action: { type: 'tank', percent: 14 } },
                    { at_seconds: 1, label: 'Bấm nút tưới tại chỗ', action: { type: 'pump', action: 'start' } },
                ],
                checks: [
                    { id: 'start', label: 'Bơm chạy', expected_seconds: 1, deadline_seconds: 6, test: view => eventSeen(view, 'watering_started') },
                    {
                        id: 'low', label: 'water_availability_changed (available → low) khi < 10%',
                        expected_seconds: Math.round(expected), deadline_seconds: late(expected, 20),
                        test: view => eventSeen(view, 'water_availability_changed', { from: 'available', to: 'low' }),
                    },
                    {
                        id: 'stopped', label: 'Bơm dừng vì thiếu nước (stop_reason low_water)',
                        expected_seconds: Math.round(expected) + 1, deadline_seconds: late(expected, 22),
                        test: view => eventSeen(view, 'watering_stopped', { reason: 'low_water' }),
                    },
                ],
            };
        },
    },
    {
        id: 'soil_sensor_fault',
        product: 'irrigation',
        title: 'Cảm biến độ ẩm đất hỏng (chế độ tự động)',
        summary: 'Đầu dò đất hỏng 2 phút ở chế độ tự động: firmware phải hoãn tưới tự động và báo lý do.',
        basis: ['Catalog: automatic_watering_suppressed (reason soil_sensor_fault); không tưới mù khi không đo được đất.'],
        chart: [soilChart],
        plan: () => ({
            duration_seconds: minutes(3),
            steps: [
                { at_seconds: 0, label: 'Chế độ tự động', action: { type: 'mode', mode: 'automatic' } },
                { at_seconds: 0, label: 'Đầu dò đất hỏng', action: { type: 'intervene', changes: { soilSensorFault: true } } },
                { at_seconds: 120, label: 'Thay đầu dò', action: { type: 'intervene', changes: { soilSensorFault: undefined } } },
            ],
            checks: [
                {
                    id: 'fault', label: 'sensor_state = fault và automatic_watering_suppressed (soil_sensor_fault)', expected_seconds: 2, deadline_seconds: 10,
                    test: view => view.value('soil_moisture_measurement', 'sensor_state') === 'fault'
                        && eventSeen(view, 'automatic_watering_suppressed', { reason: 'soil_sensor_fault' }),
                },
                {
                    id: 'no_pump', label: 'Không bơm khi không đo được đất', expected_seconds: null, hold_from_seconds: 0, deadline_seconds: 118,
                    test: view => view.value('irrigation_pump', 'pump_output_state') !== 'running',
                },
                {
                    id: 'recover', label: 'Thay xong: sensor_state = ready', expected_seconds: 122, deadline_seconds: 130,
                    test: view => view.elapsedSeconds >= 120 && view.value('soil_moisture_measurement', 'sensor_state') === 'ready',
                },
            ],
        }),
    },
    {
        id: 'roof_rain_auto',
        product: 'roof',
        title: 'Trời mưa → mái tự đóng (chế độ tự động)',
        summary: `Mái đang mở, chế độ tự động. Mưa 5 phút: ướt ${RAIN.wetDebounceMs / 1000} s thì báo mưa và đóng mái; tạnh và khô ${RAIN.dryDebounceMs / 60_000} phút thì báo hết mưa.`,
        basis: [
            `Chống dội cảm biến mưa: ướt ${RAIN.wetDebounceMs / 1000} s → có mưa, khô ${RAIN.dryDebounceMs / 60_000} phút → hết mưa (giả định; câu hỏi mở của phần cứng).`,
            'Mái chạy 5 s (Simulator); ở chế độ tự động firmware tự đóng khi có mưa và không cho mở.',
        ],
        chart: [],
        plan: () => {
            const rainStart = 10;
            const rainEnd = minutes(5);
            const detected = rainStart + RAIN.wetDebounceMs / 1000 + 2;
            const stopped = rainEnd + RAIN.dryDebounceMs / 1000 + 2;
            return {
                duration_seconds: Math.ceil(stopped + 40),
                steps: [
                    { at_seconds: 0, label: 'Trời khô (tạm bỏ qua thời tiết của Gateway)', action: { type: 'intervene', changes: { rain: false } } },
                    { at_seconds: 0, label: 'Chế độ tự động', action: { type: 'mode', mode: 'automatic' } },
                    { at_seconds: 0, label: 'Mở mái', action: { type: 'roof_open' } },
                    { at_seconds: rainStart, label: 'Bắt đầu mưa', action: { type: 'intervene', changes: { rain: true } } },
                    { at_seconds: rainEnd, label: 'Tạnh mưa', action: { type: 'intervene', changes: { rain: false } } },
                    { at_seconds: Math.ceil(stopped + 30), label: 'Theo lại thời tiết của Gateway', action: { type: 'intervene', changes: { rain: undefined } } },
                ],
                checks: [
                    {
                        id: 'rain', label: 'rain_detected = true và rain_started', expected_seconds: detected, deadline_seconds: detected + 10,
                        test: view => view.value('rain_detection', 'rain_detected') === true && eventSeen(view, 'rain_started'),
                    },
                    {
                        id: 'closed', label: 'Mái tự đóng (closed)', expected_seconds: detected + 5, deadline_seconds: detected + 20,
                        test: view => view.elapsedSeconds > rainStart && view.value('cover_controller', 'movement') === 'closed',
                    },
                    {
                        id: 'dry', label: `Hết mưa sau ${RAIN.dryDebounceMs / 60_000} phút khô (rain_stopped)`, expected_seconds: stopped, deadline_seconds: stopped + 20,
                        test: view => view.elapsedSeconds > rainEnd && view.value('rain_detection', 'rain_detected') === false && eventSeen(view, 'rain_stopped'),
                    },
                ],
            };
        },
    },
    {
        id: 'wifi_weak',
        product: 'any',
        title: 'Wi-Fi yếu (−80 dBm)',
        summary: 'Tín hiệu Wi-Fi tụt về −80 dBm trong 3 phút (vật cản, xa router) rồi trở lại mức của vị trí thiết bị.',
        basis: ['Mức tự nhiên theo ITU-R P.1238 (nhà ở, 2,4 GHz, N = 28, mất 4 dB mỗi tầng); −67 dBm là ngưỡng ổn định thường dùng (Cisco).'],
        chart: [rssiChart],
        plan: () => ({
            duration_seconds: minutes(4),
            steps: [
                { at_seconds: 0, label: 'Tín hiệu tụt −80 dBm', action: { type: 'intervene', changes: { wifiRssi: -80 } } },
                { at_seconds: minutes(3), label: 'Tín hiệu trở lại', action: { type: 'intervene', changes: { wifiRssi: undefined } } },
            ],
            checks: [
                { id: 'weak', label: 'RSSI ≤ −76 dBm', expected_seconds: 2, deadline_seconds: 20, test: view => num(view, 'system_diagnostics', 'wifi_rssi') <= -76 },
                {
                    id: 'back', label: 'Trở lại mức của vị trí (> −72 dBm)', expected_seconds: minutes(3) + 2, deadline_seconds: minutes(3) + 20,
                    test: view => view.elapsedSeconds >= minutes(3) && num(view, 'system_diagnostics', 'wifi_rssi') > -72,
                },
            ],
        }),
    },
];

export function findScenario(id: string): ScenarioDefinition | undefined {
    return SCENARIOS.find(scenario => scenario.id === id);
}

/** The catalogue as the Console lists it (plans with the default context). */
export function describeScenario(definition: ScenarioDefinition, context: ScenarioContext = DEFAULT_CONTEXT) {
    const plan = definition.plan(context);
    return {
        id: definition.id,
        product: definition.product,
        title: definition.title,
        summary: definition.summary,
        basis: definition.basis,
        chart: definition.chart,
        duration_seconds: plan.duration_seconds,
        steps: plan.steps.map(step => ({ at_seconds: step.at_seconds, label: step.label })),
        checks: plan.checks.map(check => ({
            id: check.id,
            label: check.label,
            expected_seconds: check.expected_seconds,
            deadline_seconds: check.deadline_seconds,
            invariant: check.hold_from_seconds !== undefined,
        })),
    };
}

export const scenarioProductMatches = (scenario: ScenarioDefinition, kind: string): boolean =>
    scenario.product === 'any' || scenario.product === kind;
