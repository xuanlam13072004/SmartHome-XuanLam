import crypto from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { env } from '../../config/env';
import { httpError } from '../../utils/httpError';
import { createDeviceOperation, waitForDeviceOperation } from '../device/service';
import { startRun } from '../scenes/runs';
import { paymentsAvailable } from '../payments/service';
import { vietnamDate } from '../push/labels';
import { clearVoiceFailures, recordVoiceFailure, voiceLockState } from '../voice/lockout';
import { weatherEnabled, weatherForAccount } from '../weather/service';
import { loadHomeContext, withAccount } from './context';
import { draftProblemReply, draftReply } from './drafts';
import { storeDraft } from './draftStore';
import { type GenerateFn, geminiGenerate } from './gemini';
import { answerIsGrounded, answerRequest, chartsOf, type HistoryFacts, type HistoryLookup } from './history';
import { lookUpHistory } from './historyQuery';
import { answerFallback, type WeatherLookup, weatherFacts, weatherOff } from './weatherLookup';
import { appendHistory, type PendingAction, peekPending, readHistory, savePending, takePending } from './memory';
import { type PlanOffer, planTurn, type ProposedAction } from './planner';
import { addUsage, assertQuota, listPlans, usageSummary } from './quota';
import { clip } from './text';
import { assistantTurns } from '../../metrics/registry';

/**
 * One assistant turn: quota → home context → the model's plan (checked) →
 * voice verification for commands → run through the normal device and scene
 * paths → a reply written by the server. Questions, chat and state answers
 * never run anything. Questions about the past and about the weather at home
 * are answered from the facts the server looks up (a second model call,
 * checked against those facts).
 */

export interface VoiceInput {
    transcript: string;
    verification: { accepted: boolean; reason: string | null } | null;
}

export interface ActionResult {
    kind: 'device' | 'scene';
    label: string;
    target: string;
    /** done: the device confirmed it did it (a command the user confirmed). */
    status: 'sent' | 'done' | 'pending' | 'failed' | 'refused';
    reason?: string;
    /** What follows, e.g. the door locking itself again after 30 s. */
    note?: string;
    pending_id?: string;
    confirmation?: 'confirm' | 'reauthenticate' | 'device_pin';
    /** Digits of the PIN when confirmation is 'device_pin'. */
    pin_length?: number;
}

export type TurnOutcome = 'chat' | 'action' | 'clarify' | 'confirm' | 'refused' | 'error';

const FAILURES: Record<string, string> = {
    DEVICE_NOT_FOUND: 'thiết bị không còn trong nhà',
    OPERATION_FORBIDDEN: 'bạn không có quyền làm việc này',
    OPERATION_NOT_SUPPORTED: 'thiết bị không hỗ trợ',
    OPERATION_INPUT_INVALID: 'giá trị không hợp lệ',
    REAUTHENTICATION_REQUIRED: 'cần nhập mật khẩu',
    PRODUCT_REVISION_UNAVAILABLE: 'thiết bị cần cập nhật',
    SCENE_NOT_FOUND: 'kịch bản không còn',
    SCENE_ALREADY_RUNNING: 'kịch bản đang chạy',
    SCENE_EMPTY: 'kịch bản chưa có bước nào',
    DEVICE_PIN_REQUIRED: 'cần nhập mã PIN của cửa',
    DEVICE_PIN_FORMAT_INVALID: 'mã PIN không đúng định dạng',
    CREDENTIAL_KEY_UNAVAILABLE: 'thiết bị chưa có khóa bảo mật để nhận mã PIN',
};

/** What the device answered for a command the user confirmed. */
const DEVICE_REASONS: Record<string, string> = {
    DEVICE_PIN_INVALID: 'sai mã PIN',
    DEVICE_PIN_LOCKED_OUT: 'nhập sai quá nhiều lần, mã PIN đang tạm khóa',
    DEVICE_PIN_NOT_SET: 'cửa chưa có mã PIN, hãy đặt mã PIN trong trang thiết bị',
    DEVICE_PIN_REQUIRED: 'thiết bị không nhận được mã PIN',
    DEVICE_PIN_PROOF_INVALID: 'thiết bị không đọc được mã PIN đã gửi',
    UNSAFE_DOOR_POSITION: 'cửa chưa đóng hẳn',
    ACTUATOR_BUSY: 'thiết bị đang bận',
    ACTUATOR_TIMEOUT: 'khóa không chuyển kịp',
};

const seconds = (value: unknown): number | null => (
    typeof value === 'number' && Number.isFinite(value) && value > 0 ? Math.round(value) : null
);

function failure(app: FastifyInstance, error: any): string {
    if (!error?.statusCode) app.log.warn({ error }, 'An assistant command failed unexpectedly');
    return FAILURES[error?.code] ?? 'có lỗi xảy ra';
}

function describe(action: ProposedAction): { kind: 'device' | 'scene'; label: string; target: string } {
    return action.kind === 'device'
        ? { kind: 'device', label: action.action.label, target: action.action.device }
        : { kind: 'scene', label: 'Chạy kịch bản', target: action.scene.name };
}

/** Sends a command now; a pending one comes back from the user's confirmation. */
async function execute(
    app: FastifyInstance,
    accountId: string,
    command: Omit<PendingAction, 'id' | 'confirmation' | 'label' | 'target'>,
    options: { reauthenticated: boolean; key: string; devicePin?: string },
): Promise<{ status: 'sent' | 'failed'; reason?: string; operation_id?: string }> {
    try {
        if (command.kind === 'device') {
            const created = await createDeviceOperation(app, {
                mac: command.mac!,
                instance_id: command.instance_id!,
                operation_name: command.operation!,
                input: command.input ?? {},
                idempotency_key: options.key,
                reauthenticated: options.reauthenticated,
                device_pin: options.devicePin,
            }, accountId);
            return { status: 'sent', operation_id: created.operation_id };
        }
        await startRun(app, accountId, command.scene_id!, { reauthenticated: options.reauthenticated });
        return { status: 'sent' };
    } catch (error) {
        return { status: 'failed', reason: failure(app, error) };
    }
}

/**
 * The device's answer to a command the user confirmed, as the chat shows it.
 * A wrong PIN with tries left keeps the command waiting: [retry] saves it
 * again so the user can type the PIN once more.
 */
async function settle(
    app: FastifyInstance,
    operationId: string,
    retry: () => Promise<string>,
): Promise<Pick<ActionResult, 'status' | 'reason' | 'note' | 'pending_id'>> {
    const ended = await waitForDeviceOperation(app, operationId, env.ASSISTANT_CONFIRM_WAIT_MS);
    if (!ended) return { status: 'sent', note: 'Thiết bị chưa phản hồi, bạn xem lại trạng thái sau ít giây.' };
    const result = ended.result ?? {};
    if (ended.status === 'succeeded') {
        const relock = seconds(result.relock_after_seconds);
        return { status: 'done', ...(relock ? { note: `Cửa sẽ tự khóa lại sau ${relock} giây nếu không mở cửa.` } : {}) };
    }
    const attempts = typeof result.attempts_remaining === 'number' ? result.attempts_remaining : null;
    const lockout = seconds(result.lockout_seconds);
    if (ended.reason_code === 'DEVICE_PIN_INVALID' && attempts !== null && attempts > 0) {
        return { status: 'pending', pending_id: await retry(), reason: `sai mã PIN, còn ${attempts} lần thử` };
    }
    if (ended.reason_code === 'DEVICE_PIN_INVALID' || ended.reason_code === 'DEVICE_PIN_LOCKED_OUT') {
        return {
            status: 'failed',
            reason: ended.reason_code === 'DEVICE_PIN_INVALID' ? 'sai mã PIN' : DEVICE_REASONS.DEVICE_PIN_LOCKED_OUT,
            ...(lockout ? { note: `Bàn phím và mở từ xa tạm khóa ${lockout} giây.` } : {}),
        };
    }
    if (ended.status === 'timed_out') return { status: 'failed', reason: 'thiết bị không phản hồi kịp' };
    return { status: 'failed', reason: DEVICE_REASONS[ended.reason_code ?? ''] ?? 'thiết bị từ chối lệnh' };
}

function resultLine(result: ActionResult): string {
    const what = result.kind === 'scene' ? `kịch bản "${result.target}"` : `"${result.label}" (${result.target})`;
    const What = `${what[0].toUpperCase()}${what.slice(1)}`;
    const note = result.note ? ` ${result.note}` : '';
    switch (result.status) {
        case 'sent':
            return (result.kind === 'scene' ? `Đã chạy ${what}.` : `Đã gửi lệnh ${what}.`) + note;
        case 'done':
            return result.kind === 'scene'
                ? `Đã chạy ${what}.${note}`
                : `Đã ${result.label[0].toLowerCase()}${result.label.slice(1)} (${result.target}).${note}`;
        case 'pending':
            if (result.confirmation === 'device_pin') {
                return result.reason
                    ? `Chưa mở được: ${result.reason}. Bạn nhập lại mã PIN nhé.`
                    : `${What} cần nhập mã PIN của cửa.`;
            }
            return result.confirmation === 'reauthenticate'
                ? `${What} cần nhập mật khẩu để xác nhận.`
                : `${What} cần bạn xác nhận.`;
        default:
            return `Không thực hiện được ${what}: ${result.reason}.${note}`;
    }
}

/** A plan the user may buy from the chat; the order is created only when they tap to confirm. */
export interface OfferView {
    plan: { code: string; name: string };
    months: 1 | 12 | null;
    prices: Array<{ months: 1 | 12; amount_vnd: number }>;
}

const vnd = (value: number) => `${value.toLocaleString('vi-VN')}đ`;
const term = (months: number) => (months === 12 ? '12 tháng' : '1 tháng');

function offerView(offer: PlanOffer): OfferView {
    const months = offer.months && offer.plan.prices.some(price => price.months === offer.months) ? offer.months : null;
    return { plan: { code: offer.plan.code, name: offer.plan.name }, months, prices: offer.plan.prices };
}

function offerLine(offer: OfferView, currentPlan: string): string {
    const verb = offer.plan.code === currentPlan ? 'gia hạn' : 'mua';
    const chosen = offer.prices.find(price => price.months === offer.months);
    if (chosen) {
        return `Bạn xác nhận ${verb} gói ${offer.plan.name} ${term(chosen.months)}, giá ${vnd(chosen.amount_vnd)} nhé? `
            + 'Mã thanh toán chỉ được tạo khi bạn bấm xác nhận.';
    }
    const prices = offer.prices.map(price => `${term(price.months)} ${vnd(price.amount_vnd)}`).join(', ');
    return `Gói ${offer.plan.name}: ${prices}. Bạn muốn ${verb} ${offer.prices.map(price => term(price.months)).join(' hay ')}?`;
}

/** What the forecast of the account's home says for each lookup. */
async function lookUpWeather(app: FastifyInstance, accountId: string, lookups: WeatherLookup[], now: Date): Promise<HistoryFacts[]> {
    if (lookups.length === 0) return [];
    if (!weatherEnabled()) return lookups.map(weatherOff);
    try {
        const { location, snapshot } = await weatherForAccount(app, accountId);
        return lookups.map(lookup => weatherFacts(lookup, snapshot, location?.place ?? null, now));
    } catch (error) {
        app.log.warn({ error }, 'The assistant could not read the forecast');
        return lookups.map(weatherOff);
    }
}

/**
 * Looks the history and the forecast up and has the model say it: the answer
 * may only use numbers from the facts (or the question), else the server's
 * sentence is used.
 */
async function answerFromFacts(
    app: FastifyInstance,
    accountId: string,
    generate: GenerateFn,
    message: string,
    lookups: { history: HistoryLookup[]; weather: WeatherLookup[]; now: Date },
): Promise<{ reply: string; facts: HistoryFacts[]; tokens: number; grounded: boolean }> {
    const [history, weather] = await Promise.all([
        Promise.all(lookups.history.map(lookup => lookUpHistory(app, accountId, lookup))),
        lookUpWeather(app, accountId, lookups.weather, lookups.now),
    ]);
    const facts = [...weather, ...history];
    const fallback = answerFallback(facts);
    try {
        const answer = await generate(answerRequest(message, facts));
        const text = answer.text ? clip(answer.text, 1000) : '';
        const grounded = Boolean(text) && !answer.blocked && answerIsGrounded(text, facts, message);
        return { reply: grounded ? text : fallback, facts, tokens: answer.tokens, grounded };
    } catch (error) {
        app.log.warn({ error }, 'The assistant could not phrase an answer from facts');
        return { reply: fallback, facts, tokens: 0, grounded: false };
    }
}

const PAYMENTS_CLOSED = 'Hiện ứng dụng chưa mở thanh toán nên chưa mua gói được. Bạn vẫn dùng gói hiện tại bình thường.';

/** offer_plan named a plan below the paid one the account has (not sold until it ends). */
function lowerPlanLine(current: { name: string; expires_at: string | null }): string {
    const until = current.expires_at ? ` đến ${vietnamDate(current.expires_at)}` : '';
    return `Bạn đang dùng gói ${current.name}${until} nên chưa mua được gói thấp hơn. `
        + 'Bây giờ bạn có thể gia hạn hoặc nâng cấp; khi gói hiện tại hết hạn thì gói nào cũng mua được.';
}

/** Why spoken commands are refused; null when the speaker may give them. */
async function voiceGate(app: FastifyInstance, accountId: string, voice: VoiceInput): Promise<string | null> {
    const lock = await voiceLockState(app, accountId);
    if (lock.locked_until) {
        const until = new Intl.DateTimeFormat('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit' })
            .format(new Date(lock.locked_until));
        return `Ra lệnh bằng giọng nói đang tạm khóa đến ${until} vì nhiều lần không khớp giọng. Bạn vẫn có thể gõ lệnh.`;
    }
    if (!voice.verification) {
        return 'Để ra lệnh bằng giọng nói, hãy đăng ký giọng nói trong Cá nhân → Giọng nói. Bạn vẫn có thể gõ lệnh.';
    }
    if (!voice.verification.accepted) {
        const state = await recordVoiceFailure(app, accountId);
        const reason = voice.verification.reason === 'spoof_suspected'
            ? 'giọng nói có vẻ được phát lại từ loa' : 'giọng nói không khớp với chủ tài khoản';
        return state.locked_until
            ? `Mình không thực hiện vì ${reason}. Ra lệnh bằng giọng nói đã bị tạm khóa 15 phút.`
            : `Mình không thực hiện vì ${reason}.`;
    }
    await clearVoiceFailures(app, accountId);
    return null;
}

export async function runAssistantTurn(
    app: FastifyInstance,
    accountId: string,
    input: { channel: 'voice' | 'text'; message: string; voice?: VoiceInput },
    generate: GenerateFn = geminiGenerate(app.log),
) {
    const message = clip(input.message, 500);
    if (!message) throw httpError(400, 'ASSISTANT_EMPTY_MESSAGE', 'Hãy nhập hoặc nói một câu.');
    const quota = await assertQuota(app, accountId);
    const [home, history, plans] = await Promise.all([
        loadHomeContext(app, accountId), readHistory(app, accountId), listPlans(app),
    ]);
    const payments = paymentsAvailable();
    const context = withAccount(home, {
        plan: quota.plan, used_tokens: quota.used_tokens, resets_at: quota.resets_at, plans, payments,
    });
    const plan = await planTurn(generate, { context, history, message });
    const looked = !plan.blocked && (plan.lookups.length > 0 || plan.weather.length > 0)
        ? await answerFromFacts(app, accountId, generate, message, { history: plan.lookups, weather: plan.weather, now: context.now })
        : null;
    const tokens = plan.tokens + (looked?.tokens ?? 0);
    if (tokens > 0) await addUsage(app, accountId, tokens);

    const turnId = crypto.randomUUID();
    const results: ActionResult[] = [];
    let reply: string;
    let outcome: TurnOutcome;
    const voiceVerified = input.voice?.verification ? input.voice.verification.accepted : null;
    const offer = !plan.blocked && plan.offer && payments ? offerView(plan.offer) : null;
    const lowerOffer = !plan.blocked && !plan.offer && plan.dropped.some(item => item.name === 'offer_plan' && item.reason === 'lower_plan');
    const offerText = plan.blocked ? null
        : plan.offer ? (offer ? offerLine(offer, quota.plan.code) : PAYMENTS_CLOSED)
            : lowerOffer ? lowerPlanLine(quota.plan) : null;
    // A draft is only shown; the user saves it (POST /assistant/drafts/:id/save).
    const draft = !plan.blocked && plan.draft ? await storeDraft(app, accountId, plan.draft) : null;
    const extras = [offerText, draft ? draftReply(draft) : null].filter((item): item is string => Boolean(item));
    const confirms = Boolean(offer || draft);
    const failedDraft = draft || plan.blocked ? undefined : plan.dropped.find(item => item.name === 'draft_automation');

    if (plan.blocked) {
        reply = 'Xin lỗi, mình không thể trả lời yêu cầu này.';
        outcome = 'refused';
    } else if (plan.actions.length > 0) {
        const refusal = input.channel === 'voice' ? await voiceGate(app, accountId, input.voice!) : null;
        if (refusal) {
            results.push(...plan.actions.map(action => ({ ...describe(action), status: 'refused' as const })));
            reply = refusal;
            outcome = 'refused';
        } else {
            for (const [index, action] of plan.actions.entries()) {
                const base = describe(action);
                const command = action.kind === 'device'
                    ? {
                        kind: 'device' as const, mac: action.action.mac, instance_id: action.action.instance_id,
                        operation: action.action.operation, input: action.input,
                    }
                    : { kind: 'scene' as const, scene_id: action.scene.scene_id };
                const confirmation = action.kind === 'device'
                    ? action.action.confirmation : (action.scene.protected ? 'reauthenticate' : null);
                const pin = action.kind === 'device' && action.action.pin_length
                    ? { pin_length: action.action.pin_length } : {};
                if (confirmation) {
                    const pendingId = await savePending(app, accountId, { ...command, ...base, confirmation, ...pin });
                    results.push({ ...base, status: 'pending', pending_id: pendingId, confirmation, ...pin });
                } else {
                    const { operation_id: _, ...sent } = await execute(app, accountId, command, {
                        reauthenticated: false, key: `assistant:${turnId}:${index}`,
                    });
                    results.push({ ...base, ...sent });
                }
            }
            reply = results.map(resultLine).join(' ');
            outcome = results.some(item => item.status === 'pending') ? 'confirm'
                : results.some(item => item.status === 'sent') ? 'action' : 'error';
        }
        if (looked) reply = [looked.reply, reply].join(' ');
        if (extras.length > 0) reply = [reply, ...extras].join(' ');
        if (confirms) outcome = 'confirm';
    } else if (extras.length > 0) {
        reply = [...(looked ? [looked.reply] : []), ...extras].join(' ');
        outcome = confirms ? 'confirm' : 'chat';
    } else if (looked) {
        reply = looked.reply;
        outcome = 'chat';
    } else if (plan.clarification) {
        reply = plan.clarification.question;
        outcome = 'clarify';
    } else if (failedDraft) {
        // Never the model's own words here: it might claim something was set up.
        reply = draftProblemReply(failedDraft.reason, failedDraft.detail)
            ?? 'Mình chưa soạn được việc này. Bạn nói rõ thiết bị, thời gian và việc cần làm giúp mình nhé.';
        outcome = 'clarify';
    } else if (plan.text) {
        reply = clip(plan.text, 2000);
        outcome = 'chat';
    } else {
        reply = plan.dropped.length > 0
            ? 'Mình chưa chắc bạn muốn làm gì. Bạn nói rõ thiết bị và việc cần làm giúp mình nhé.'
            : 'Mình chưa hiểu ý bạn, bạn nói lại giúp mình nhé.';
        outcome = 'clarify';
    }

    await appendHistory(app, accountId, [
        { role: 'user', text: message },
        {
            role: 'model', text: reply, ...(outcome === 'clarify' ? { clarify: true } : {}),
            ...(looked && plan.lookups.length > 0 ? { history: true } : {}),
        },
    ]);
    await app.pg.query(
        `INSERT INTO assistant_turns (id, account_id, channel, message, reply, outcome, actions, tokens, voice_verified)
         VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb, $8, $9)`,
        [turnId, accountId, input.channel, message, clip(reply, 4000), outcome,
            JSON.stringify([
                ...results.map(({ pending_id: _, ...rest }) => rest),
                ...(offer ? [{ kind: 'offer', plan: offer.plan.code, months: offer.months }] : []),
                ...(draft ? [{ kind: 'draft', draft: draft.kind, name: draft.name }] : []),
                // The place of a weather lookup is not kept (it says where the user lives).
                ...(looked ? looked.facts.map(item => ({
                    kind: 'history', what: item.kind, target: item.kind === 'weather' ? null : item.device ?? item.of ?? null,
                    period: item.period, grounded: looked.grounded,
                })) : []),
            ]), tokens, voiceVerified],
    );
    assistantTurns.inc({ channel: input.channel, outcome });
    const usage = await usageSummary(app, accountId);
    return {
        turn_id: turnId,
        message,
        reply,
        outcome,
        actions: results,
        clarification: outcome === 'clarify' && plan.clarification ? plan.clarification : null,
        offer,
        draft,
        /** Devices whose activity chart the app offers next to a history answer. */
        charts: looked ? chartsOf(plan.lookups) : [],
        usage: { used_tokens: usage.used_tokens, monthly_tokens: usage.plan.monthly_tokens, plan: usage.plan.code },
    };
}

/**
 * Runs a command the user confirmed (the password or the door PIN first when
 * it needs one) and, for a device, waits for what the device did: "đã mở
 * khóa" only once the lock reports it, a wrong PIN says how many tries are
 * left. The PIN is never stored or written to the chat history.
 */
export async function confirmPending(
    app: FastifyInstance,
    accountId: string,
    pendingId: string,
    reauthenticated: boolean,
    devicePin?: string,
) {
    const pending = await peekPending(app, accountId, pendingId);
    if (!pending) {
        throw httpError(404, 'ASSISTANT_PENDING_NOT_FOUND', 'Yêu cầu xác nhận đã hết hạn, hãy nói lại lệnh.');
    }
    if (pending.confirmation === 'reauthenticate' && !reauthenticated) {
        throw httpError(403, 'REAUTHENTICATION_REQUIRED', 'Recent reauthentication is required');
    }
    if (pending.confirmation === 'device_pin') {
        if (!devicePin) throw httpError(403, 'DEVICE_PIN_REQUIRED', 'Nhập mã PIN của cửa để mở khóa.');
        if (!/^\d+$/.test(devicePin) || (pending.pin_length && devicePin.length !== pending.pin_length)) {
            throw httpError(400, 'DEVICE_PIN_FORMAT_INVALID', `Mã PIN gồm ${pending.pin_length ?? 6} chữ số.`);
        }
    }
    const taken = await takePending(app, accountId, pendingId);
    if (!taken) throw httpError(404, 'ASSISTANT_PENDING_NOT_FOUND', 'Yêu cầu xác nhận đã hết hạn, hãy nói lại lệnh.');
    const outcome = await execute(app, accountId, taken, {
        reauthenticated,
        key: `assistant:confirm:${taken.id}`,
        devicePin: taken.confirmation === 'device_pin' ? devicePin : undefined,
    });
    const { operation_id: operationId, ...sent } = outcome;
    const { id: _, ...again } = taken;
    const settled = operationId
        ? await settle(app, operationId, () => savePending(app, accountId, again))
        : sent;
    const result: ActionResult = {
        kind: taken.kind,
        label: taken.label,
        target: taken.target,
        ...settled,
        ...(settled.status === 'pending' ? {
            confirmation: taken.confirmation,
            ...(taken.pin_length ? { pin_length: taken.pin_length } : {}),
        } : {}),
    };
    const reply = resultLine(result);
    await appendHistory(app, accountId, [{ role: 'model', text: reply }]);
    return { action: result, reply };
}

export async function purgeOldAssistantTurns(app: FastifyInstance): Promise<number> {
    const result = await app.pg.query(
        `DELETE FROM assistant_turns WHERE id IN (
             SELECT id FROM assistant_turns WHERE created_at < NOW() - make_interval(days => $1) LIMIT 5000)`,
        [env.ASSISTANT_TURN_RETENTION_DAYS],
    );
    return result.rowCount ?? 0;
}
