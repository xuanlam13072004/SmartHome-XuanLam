import crypto from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import type { Pool, PoolClient } from 'pg';
import { REDIS_CHANNELS } from '../../../../shared/constants';
import { env } from '../../config/env';
import { httpError } from '../../utils/httpError';
import { appendHistory } from '../assistant/memory';
import { vietnamDate } from '../push/labels';
import { buildVietQr, findOrderCode, isOrderCode, newOrderCode } from './vietqr';

/**
 * Buying an assistant plan (docs/architecture/payments.md): the server prices
 * an order, the user transfers by VietQR with the order code in the note, and
 * the transfer is matched by the SePay webhook or confirmed by staff (Admin
 * Console, CLI), after the customer's "Tôi đã chuyển khoản" or not. Full
 * payment extends `account_plans`.
 */

/** What payments need from the app; the CLI passes the same without Fastify. */
export interface PaymentDeps {
    pg: Pool;
    redis: FastifyInstance['redis'] | null;
    log: { info(obj: unknown, msg?: string): void; warn(obj: unknown, msg?: string): void };
}

type Via = 'sepay' | 'manual';

export const ORDER_COLUMNS = `o.id, o.code, o.account_id, o.plan_code, p.name AS plan_name, o.months, o.amount_vnd, o.status,
    o.expires_at, o.received_vnd, o.paid_at, o.paid_via, o.plan_expires_at, o.created_at,
    o.reported_at, o.staff_note, o.applied_plan_code, applied.name AS applied_plan_name`;

/** The order with its plan and the plan its payment went to (ORDER_COLUMNS). */
export const ORDER_FROM = `payment_orders AS o JOIN assistant_plans AS p ON p.code = o.plan_code
    LEFT JOIN assistant_plans AS applied ON applied.code = o.applied_plan_code`;

export function bankConfigured(): boolean {
    return Boolean(env.PAYMENT_BANK_BIN && env.PAYMENT_BANK_ACCOUNT);
}

/** Payments are on (`bank`) and the receiving account is set. */
export function paymentsAvailable(): boolean {
    return env.PAYMENT_MODE === 'bank' && bankConfigured();
}

function iso(value: Date | string | null | undefined): string | null {
    return value ? new Date(value).toISOString() : null;
}

export function orderView(row: any) {
    const reported = Boolean(row.reported_at);
    // A reported order waits for staff: its QR time no longer matters.
    const expired = row.status === 'pending' && !reported && new Date(row.expires_at).getTime() <= Date.now();
    const status: string = row.status === 'pending' ? (reported ? 'reported' : expired ? 'expired' : 'pending') : row.status;
    const remaining = Math.max(0, Number(row.amount_vnd) - Number(row.received_vnd));
    const open = status === 'pending' || status === 'reported' || status === 'review';
    return {
        code: row.code as string,
        plan: { code: row.plan_code as string, name: row.plan_name as string },
        months: Number(row.months),
        amount_vnd: Number(row.amount_vnd),
        received_vnd: Number(row.received_vnd),
        /**
         * pending · reported (the customer says it is paid; staff check the bank) ·
         * expired · review (part paid) · paid · cancelled
         */
        status,
        expires_at: iso(row.expires_at),
        created_at: iso(row.created_at),
        /** "Tôi đã chuyển khoản" (also on a part-paid order: the rest is sent). */
        reported_at: iso(row.reported_at),
        paid_at: iso(row.paid_at),
        paid_via: row.paid_via as string | null,
        /** The plan the payment went to: the order's, or the higher plan the account had. */
        applied_plan: row.applied_plan_code
            ? { code: row.applied_plan_code as string, name: row.applied_plan_name as string }
            : null,
        plan_expires_at: iso(row.plan_expires_at),
        /** Why staff cancelled it, for the customer. */
        staff_note: row.status === 'cancelled' ? (row.staff_note as string | null) ?? null : null,
        transfer: open && paymentsAvailable() && remaining > 0 ? {
            bank_name: env.PAYMENT_BANK_NAME || null,
            bank_bin: env.PAYMENT_BANK_BIN,
            account_number: env.PAYMENT_BANK_ACCOUNT,
            account_name: env.PAYMENT_ACCOUNT_NAME || null,
            amount_vnd: remaining,
            note: row.code as string,
            qr: buildVietQr({ bin: env.PAYMENT_BANK_BIN, account: env.PAYMENT_BANK_ACCOUNT, amount: remaining, note: row.code }),
        } : null,
    };
}

export type OrderView = ReturnType<typeof orderView>;

async function loadOrder(db: Pool | PoolClient, where: string, params: unknown[], lock = false) {
    const result = await db.query(
        `SELECT ${ORDER_COLUMNS} FROM ${ORDER_FROM}
         WHERE ${where}${lock ? ' FOR UPDATE OF o' : ''}`,
        params,
    );
    return result.rows[0] ?? null;
}

/** The paid plan the account has now (null on the free plan), with its monthly price. */
export async function activePaidPlan(db: Pool | PoolClient, accountId: string) {
    const row = (await db.query(
        `SELECT plan.code, plan.name, plan.price_vnd, paid.expires_at
         FROM account_plans AS paid JOIN assistant_plans AS plan ON plan.code = paid.plan_code
         WHERE paid.account_id = $1 AND paid.expires_at > NOW()`,
        [accountId],
    )).rows[0];
    return row
        ? { code: row.code as string, name: row.name as string, price_vnd: Number(row.price_vnd), expires_at: new Date(row.expires_at) }
        : null;
}

/**
 * While a paid plan lasts, a cheaper one is not sold (it would cut the
 * allowance the customer paid for): renew it, upgrade, or wait until it ends.
 */
export function belowPlan(current: { price_vnd: number } | null, price: number): boolean {
    return current !== null && price < current.price_vnd;
}

const lowerPlanRefused = (current: { name: string; expires_at: Date | string }) => httpError(409, 'PAYMENT_PLAN_LOWER',
    `Bạn đang dùng gói ${current.name} đến ${vietnamDate(current.expires_at)}. Gói thấp hơn mua được sau ngày đó.`);

/** Tells the account's open apps (event `payment_updated`); best effort. */
async function publishOrder(deps: PaymentDeps, row: any) {
    if (!deps.redis) return;
    try {
        await deps.redis.publish(REDIS_CHANNELS.ACCOUNT_EVENT, JSON.stringify({
            account_id: row.account_id,
            event: 'payment_updated',
            data: { order: orderView(row) },
        }));
    } catch (error) {
        deps.log.warn({ error }, 'Failed to publish a payment update');
    }
}

async function inTransaction<T>(pool: Pool, work: (client: PoolClient) => Promise<T>): Promise<T> {
    const client = await pool.connect();
    try {
        await client.query('BEGIN');
        const result = await work(client);
        await client.query('COMMIT');
        return result;
    } catch (error) {
        await client.query('ROLLBACK');
        throw error;
    } finally {
        client.release();
    }
}

// ── Plans and orders ───────────────────────────────────────────────────────

export async function paymentOptions(app: FastifyInstance, accountId: string) {
    const [result, current] = await Promise.all([
        app.pg.query(
            `SELECT code, name, monthly_tokens, price_vnd, price_12m_vnd FROM assistant_plans
             WHERE is_active AND price_vnd > 0 ORDER BY position`,
        ),
        activePaidPlan(app.pg, accountId),
    ]);
    return {
        /** off · bank (VietQR) */
        mode: env.PAYMENT_MODE,
        available: paymentsAvailable(),
        bank_name: paymentsAvailable() ? env.PAYMENT_BANK_NAME || null : null,
        order_minutes: env.PAYMENT_ORDER_TTL_MINUTES,
        /** What this account can buy now: not the plans below the paid one it has. */
        plans: result.rows.filter(row => !belowPlan(current, Number(row.price_vnd))).map(row => ({
            code: row.code,
            name: row.name,
            monthly_tokens: Number(row.monthly_tokens),
            prices: [
                { months: 1, amount_vnd: Number(row.price_vnd) },
                { months: 12, amount_vnd: Number(row.price_12m_vnd ?? row.price_vnd * 12) },
            ],
        })),
    };
}

/**
 * A new order replaces the account's unpaid one (one QR at a time), except
 * an order reported as paid: that one waits for staff, and no new order is
 * made meanwhile.
 */
export async function createOrder(app: FastifyInstance, accountId: string, input: { plan_code: string; months: 1 | 12 }) {
    if (!paymentsAvailable()) throw httpError(503, 'PAYMENT_UNAVAILABLE', 'Thanh toán chưa được bật.');
    const plan = (await app.pg.query(
        'SELECT code, price_vnd, price_12m_vnd FROM assistant_plans WHERE code = $1 AND is_active AND price_vnd > 0',
        [input.plan_code],
    )).rows[0];
    if (!plan) throw httpError(400, 'PAYMENT_PLAN_INVALID', 'Gói này không mua được.');
    const amount = input.months === 12 ? Number(plan.price_12m_vnd ?? plan.price_vnd * 12) : Number(plan.price_vnd);
    const row = await inTransaction(app.pg, async (client) => {
        const account = await client.query(`SELECT 1 FROM accounts WHERE id = $1 AND status = 'active' FOR UPDATE`, [accountId]);
        if (!account.rows[0]) throw httpError(404, 'ACCOUNT_NOT_FOUND', 'Account not found');
        const current = await activePaidPlan(client, accountId);
        if (current && belowPlan(current, Number(plan.price_vnd))) throw lowerPlanRefused(current);
        const reported = (await client.query(
            `SELECT code FROM payment_orders
             WHERE account_id = $1 AND reported_at IS NOT NULL AND status IN ('pending', 'review') LIMIT 1`,
            [accountId],
        )).rows[0];
        if (reported) {
            throw httpError(409, 'PAYMENT_ORDER_REPORTED',
                `Đơn ${reported.code} bạn báo đã chuyển khoản đang chờ xác nhận. Khi đơn đó xong bạn mới tạo được đơn mới.`);
        }
        await client.query(
            `UPDATE payment_orders SET status = 'cancelled' WHERE account_id = $1 AND status = 'pending' AND reported_at IS NULL`,
            [accountId],
        );
        for (let attempt = 0; ; attempt += 1) {
            const code = newOrderCode();
            const inserted = await client.query(
                `INSERT INTO payment_orders (code, account_id, plan_code, months, amount_vnd, expires_at)
                 VALUES ($1, $2, $3, $4, $5, NOW() + make_interval(mins => $6))
                 ON CONFLICT (code) DO NOTHING RETURNING id`,
                [code, accountId, plan.code, input.months, amount, env.PAYMENT_ORDER_TTL_MINUTES],
            );
            if (inserted.rows[0]) return loadOrder(client, 'o.id = $1', [inserted.rows[0].id]);
            if (attempt >= 4) throw new Error('Could not allocate an order code');
        }
    });
    return orderView(row);
}

export async function getOrder(app: FastifyInstance, accountId: string, code: string) {
    const row = isOrderCode(code) ? await loadOrder(app.pg, 'o.code = $1 AND o.account_id = $2', [code, accountId]) : null;
    if (!row) throw httpError(404, 'PAYMENT_ORDER_NOT_FOUND', 'Không tìm thấy đơn hàng.');
    return orderView(row);
}

/** The last 20 orders; cancelled ones only when staff cancelled them (the customer sees why). */
export async function listOrders(app: FastifyInstance, accountId: string) {
    const result = await app.pg.query(
        `SELECT ${ORDER_COLUMNS} FROM ${ORDER_FROM}
         WHERE o.account_id = $1 AND (o.status <> 'cancelled' OR o.staff_note IS NOT NULL)
         ORDER BY o.created_at DESC LIMIT 20`,
        [accountId],
    );
    return result.rows.map(orderView);
}

/** The customer cancels an order still waiting, unless they reported it paid (staff decide then). */
export async function cancelOrder(app: FastifyInstance, accountId: string, code: string) {
    const result = await app.pg.query(
        `UPDATE payment_orders SET status = 'cancelled'
         WHERE code = $1 AND account_id = $2 AND status = 'pending' AND reported_at IS NULL RETURNING id`,
        [code, accountId],
    );
    if (result.rows[0]) return;
    const order = isOrderCode(code) ? await loadOrder(app.pg, 'o.code = $1 AND o.account_id = $2', [code, accountId]) : null;
    if (order?.status === 'pending' && order.reported_at) {
        throw httpError(409, 'PAYMENT_ORDER_REPORTED',
            'Bạn đã báo chuyển khoản cho đơn này. Kế toán sẽ kiểm tra rồi xác nhận hoặc hủy giúp bạn.');
    }
    throw httpError(409, 'PAYMENT_ORDER_NOT_OPEN', 'Đơn hàng không còn chờ thanh toán.');
}

/**
 * "Tôi đã chuyển khoản": the customer says the money is sent. The order then
 * waits for staff (Admin Console → Thanh toán → Chờ xác nhận), who look for
 * its code among the bank's incoming transfers. Saying it again changes nothing.
 */
export async function reportOrder(deps: PaymentDeps, accountId: string, code: string) {
    const result = await inTransaction(deps.pg, async (client) => {
        const order = isOrderCode(code)
            ? await loadOrder(client, 'o.code = $1 AND o.account_id = $2', [code, accountId], true) : null;
        if (!order) throw httpError(404, 'PAYMENT_ORDER_NOT_FOUND', 'Không tìm thấy đơn hàng.');
        if (order.status === 'cancelled') throw httpError(409, 'PAYMENT_ORDER_NOT_OPEN', 'Đơn hàng đã hủy.');
        if (order.status === 'paid' || order.reported_at) return { orderId: order.id as string, changed: false };
        await client.query('UPDATE payment_orders SET reported_at = NOW() WHERE id = $1', [order.id]);
        return { orderId: order.id as string, changed: true };
    });
    const row = await loadOrder(deps.pg, 'o.id = $1', [result.orderId]);
    if (result.changed) {
        await publishOrder(deps, row);
        deps.log.info({ order: row.code }, 'Payment reported by the customer');
    }
    return orderView(row);
}

// ── Receiving money ────────────────────────────────────────────────────────

/**
 * Extends [accountId]'s plan by [period] (months bought, or days given by the
 * administrator): the same active plan continues from its current end; a
 * higher plan starts now and the unused time of the old one is converted at
 * the two monthly prices. A lower plan never replaces a paid plan that still
 * runs (money arriving late for an old order): that plan gets longer by what
 * [period] is worth at its price. Returns the plan and its new end. The caller
 * holds a transaction.
 */
export async function extendPlan(
    client: PoolClient,
    accountId: string,
    planCode: string,
    period: { months?: number; days?: number },
): Promise<{ planCode: string; expiresAt: Date }> {
    const current = (await client.query(
        `SELECT paid.plan_code, paid.expires_at, paid.expires_at > NOW() AS active, plan.price_vnd
         FROM account_plans AS paid JOIN assistant_plans AS plan ON plan.code = paid.plan_code
         WHERE paid.account_id = $1 FOR UPDATE OF paid`,
        [accountId],
    )).rows[0];
    const newPrice = Number((await client.query('SELECT price_vnd FROM assistant_plans WHERE code = $1', [planCode])).rows[0].price_vnd);
    if (current?.active && current.plan_code !== planCode && belowPlan({ price_vnd: Number(current.price_vnd) }, newPrice)) {
        const longer = (await client.query(
            `UPDATE account_plans SET expires_at = expires_at + make_interval(secs => floor(
                 EXTRACT(EPOCH FROM (NOW() + make_interval(months => $2, days => $3)) - NOW()) * $4::numeric / $5::numeric
             )::double precision)
             WHERE account_id = $1 RETURNING plan_code, expires_at`,
            [accountId, period.months ?? 0, period.days ?? 0, newPrice, Number(current.price_vnd)],
        )).rows[0];
        return { planCode: longer.plan_code, expiresAt: new Date(longer.expires_at) };
    }
    const samePlan = current?.active && current.plan_code === planCode;
    const creditSeconds = current?.active && !samePlan && Number(current.price_vnd) > 0 && newPrice > 0
        ? Math.floor(((new Date(current.expires_at).getTime() - Date.now()) / 1000) * Number(current.price_vnd) / newPrice)
        : 0;
    const plan = (await client.query(
        `INSERT INTO account_plans (account_id, plan_code, started_at, expires_at)
         VALUES ($1, $2, NOW(), (CASE WHEN $3::boolean THEN $4::timestamptz ELSE NOW() END)
                 + make_interval(months => $5, days => $7) + make_interval(secs => $6))
         ON CONFLICT (account_id) DO UPDATE SET
             started_at = CASE WHEN $3::boolean THEN account_plans.started_at ELSE NOW() END,
             plan_code = EXCLUDED.plan_code,
             expires_at = EXCLUDED.expires_at
         RETURNING plan_code, expires_at`,
        [accountId, planCode, Boolean(samePlan), samePlan ? current.expires_at : null,
            period.months ?? 0, creditSeconds, period.days ?? 0],
    )).rows[0];
    return { planCode: plan.plan_code, expiresAt: new Date(plan.expires_at) };
}

/**
 * Adds [amount] to a locked order. Once the order is fully paid the plan is
 * extended (extendPlan). A late transfer (after the QR expired) or one for a
 * replaced order is still honoured: the money arrived. A part payment ends a
 * "Tôi đã chuyển khoản" report: the customer sends the rest and reports again.
 */
async function applyPayment(client: PoolClient, order: any, amount: number, via: Via) {
    if (order.status === 'paid') return { outcome: 'already_paid' as const, changed: false };
    const received = Number(order.received_vnd) + amount;
    if (received < Number(order.amount_vnd)) {
        await client.query(
            `UPDATE payment_orders SET status = 'review', received_vnd = $2, reported_at = NULL WHERE id = $1`,
            [order.id, received],
        );
        return { outcome: 'partial' as const, changed: true };
    }
    const plan = await extendPlan(client, order.account_id, order.plan_code, { months: Number(order.months) });
    await client.query(
        `UPDATE payment_orders SET status = 'paid', received_vnd = $2, paid_at = NOW(), paid_via = $3,
             plan_expires_at = $4, applied_plan_code = $5
         WHERE id = $1`,
        [order.id, received, via, plan.expiresAt, plan.planCode],
    );
    return { outcome: 'paid' as const, changed: true };
}

/** What the assistant remembers of a payment, so a chat right after it knows the plan changed. */
function paymentNote(row: any): string | null {
    const amount = (value: number) => `${value.toLocaleString('vi-VN')}đ`;
    if (row.status === 'paid') {
        const until = vietnamDate(row.plan_expires_at);
        const plan = row.applied_plan_name ?? row.plan_name;
        if (row.applied_plan_code && row.applied_plan_code !== row.plan_code) {
            return `Đã nhận ${amount(Number(row.received_vnd))} cho đơn ${row.code} (gói ${row.plan_name}). `
                + `Vì đang dùng gói ${plan}, số tiền được đổi thành thêm thời gian gói ${plan}, đến ${until}.`;
        }
        return `Đã nhận ${amount(Number(row.received_vnd))} cho đơn ${row.code}. Gói ${plan} đã kích hoạt đến ${until}.`;
    }
    if (row.status === 'review') {
        return `Đơn ${row.code}: đã nhận ${amount(Number(row.received_vnd))}, còn thiếu ${amount(Number(row.amount_vnd) - Number(row.received_vnd))}.`;
    }
    if (row.status === 'cancelled' && row.staff_note) return `Đơn ${row.code} đã bị hủy. Lý do: ${row.staff_note}`;
    return null;
}

async function settle(deps: PaymentDeps, orderId: string) {
    const row = await loadOrder(deps.pg, 'o.id = $1', [orderId]);
    if (row) {
        await publishOrder(deps, row);
        const note = paymentNote(row);
        if (note && deps.redis) {
            await appendHistory({ redis: deps.redis }, row.account_id, [{ role: 'model', text: note }])
                .catch(error => deps.log.warn({ error }, 'Failed to note a payment in the assistant history'));
        }
        deps.log.info({ order: row.code, status: row.status, via: row.paid_via }, 'Payment order updated');
    }
    return row ? orderView(row) : null;
}

/** Written in the same transaction as a change made by staff (admin page or CLI). */
export type StaffAudit = (client: PoolClient, order: { id: string; code: string; account_id: string }, outcome: string) => Promise<void>;

/**
 * Confirmation by staff (admin page or CLI): a transfer seen in the bank's
 * incoming money, whether the customer reported it or the webhook missed it.
 * [amount] defaults to what is still owed. Late money still pays an order that
 * expired or was replaced.
 */
export async function confirmOrderManually(deps: PaymentDeps, code: string, amount?: number, audit?: StaffAudit) {
    const result = await inTransaction(deps.pg, async (client) => {
        const order = isOrderCode(code) ? await loadOrder(client, 'o.code = $1', [code], true) : null;
        if (!order) throw httpError(404, 'PAYMENT_ORDER_NOT_FOUND', `No order ${code}`);
        const paid = amount ?? Number(order.amount_vnd) - Number(order.received_vnd);
        if (!(paid > 0)) throw httpError(400, 'PAYMENT_AMOUNT_INVALID', 'Nothing left to pay');
        const applied = await applyPayment(client, order, paid, 'manual');
        await client.query(
            `INSERT INTO payment_transactions (provider, provider_ref, amount_vnd, content, order_id, outcome)
             VALUES ('manual', $1, $2, $3, $4, $5)`,
            [`manual:${crypto.randomUUID()}`, paid, code, order.id, applied.outcome],
        );
        if (audit) await audit(client, order, applied.outcome);
        return { orderId: order.id as string, outcome: applied.outcome };
    });
    return { outcome: result.outcome, order: await settle(deps, result.orderId) };
}

/**
 * Cancels an order still waiting for money (admin page or CLI), reported or
 * not; [note] says why and is shown to the customer, whose app is told.
 */
export async function cancelOrderByStaff(deps: PaymentDeps, code: string, note: string, audit?: StaffAudit) {
    const orderId = await inTransaction(deps.pg, async (client) => {
        const order = isOrderCode(code) ? await loadOrder(client, 'o.code = $1', [code], true) : null;
        if (!order) throw httpError(404, 'PAYMENT_ORDER_NOT_FOUND', `No order ${code}`);
        if (order.status !== 'pending' && order.status !== 'review') {
            throw httpError(409, 'PAYMENT_ORDER_NOT_OPEN', 'Đơn hàng không còn chờ thanh toán.');
        }
        await client.query(`UPDATE payment_orders SET status = 'cancelled', staff_note = $2 WHERE id = $1`,
            [order.id, note.trim().slice(0, 300)]);
        if (audit) await audit(client, order, 'cancelled');
        return order.id as string;
    });
    return settle(deps, orderId);
}

/** SePay's transactionDate is Vietnam local time ("2026-11-22 11:20:05"). */
function vietnamTime(value: unknown): Date | null {
    const text = String(value ?? '');
    if (!/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(text)) return null;
    const date = new Date(`${text.replace(' ', 'T')}+07:00`);
    return Number.isNaN(date.getTime()) ? null : date;
}

/**
 * One SePay notification. Stored once (its id), whatever it is; an incoming
 * transfer to our account whose note carries an order code pays that order.
 */
export async function handleSepayTransaction(deps: PaymentDeps, payload: Record<string, any>) {
    const ref = String(payload.id ?? '').slice(0, 100);
    const amount = Number(payload.transferAmount);
    if (!ref || !Number.isFinite(amount)) throw httpError(400, 'PAYMENT_PAYLOAD_INVALID', 'Invalid payload');
    const content = String(payload.content ?? payload.description ?? '').slice(0, 500);
    const accounts = [payload.accountNumber, payload.subAccount].filter(Boolean).map(String);
    const code = isOrderCode(String(payload.code ?? '').toUpperCase())
        ? String(payload.code).toUpperCase() : findOrderCode(content);

    const result = await inTransaction(deps.pg, async (client) => {
        const inserted = await client.query(
            `INSERT INTO payment_transactions (provider, provider_ref, amount_vnd, content, account_number, transferred_at, outcome)
             VALUES ('sepay', $1, $2, $3, $4, $5, 'unmatched')
             ON CONFLICT (provider, provider_ref) DO NOTHING RETURNING id`,
            [ref, Math.round(amount), content, accounts[0]?.slice(0, 40) ?? null, vietnamTime(payload.transactionDate)],
        );
        if (!inserted.rows[0]) return { duplicate: true, orderId: null as string | null, outcome: null as string | null };
        let outcome: string = 'unmatched';
        let orderId: string | null = null;
        if (payload.transferType !== 'in' || amount <= 0) {
            outcome = 'outgoing';
        } else if (env.PAYMENT_BANK_ACCOUNT && !accounts.includes(env.PAYMENT_BANK_ACCOUNT)) {
            outcome = 'other_account';
        } else if (code) {
            const order = await loadOrder(client, 'o.code = $1', [code], true);
            if (order) {
                orderId = order.id;
                outcome = (await applyPayment(client, order, Math.round(amount), 'sepay')).outcome;
            }
        }
        await client.query('UPDATE payment_transactions SET outcome = $2, order_id = $3 WHERE id = $1',
            [inserted.rows[0].id, outcome, orderId]);
        return { duplicate: false, orderId, outcome };
    });
    if (result.duplicate) return { duplicate: true };
    if (result.outcome !== 'paid' && result.outcome !== 'partial') {
        deps.log.warn({ ref, outcome: result.outcome }, 'SePay transaction needs review');
    }
    if (result.orderId) await settle(deps, result.orderId);
    await warnNearQuota(deps);
    return { duplicate: false, outcome: result.outcome };
}

/** SePay FREE allows 50 transactions a month; more are billed. */
export async function sepayTransactionsThisMonth(pg: Pool): Promise<number> {
    const result = await pg.query(
        `SELECT count(*)::int AS count FROM payment_transactions
         WHERE provider = 'sepay'
           AND received_at >= date_trunc('month', NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh') AT TIME ZONE 'Asia/Ho_Chi_Minh'`,
    );
    return result.rows[0].count;
}

async function warnNearQuota(deps: PaymentDeps) {
    const used = await sepayTransactionsThisMonth(deps.pg);
    if (used >= env.SEPAY_MONTHLY_LIMIT - 5) {
        deps.log.warn({ used, limit: env.SEPAY_MONTHLY_LIMIT }, 'SePay monthly transactions near the plan limit');
    }
}

// ── Webhook authentication ─────────────────────────────────────────────────

function sameText(a: string, b: string): boolean {
    const left = Buffer.from(a);
    const right = Buffer.from(b);
    return left.length === right.length && crypto.timingSafeEqual(left, right);
}

/**
 * SePay signs with HMAC-SHA256 over "{timestamp}.{raw body}" (headers
 * X-SePay-Signature: sha256=<hex>, X-SePay-Timestamp, 5-minute window), or
 * sends "Authorization: Apikey <key>". The secret is preferred when both are set.
 */
export function verifySepayRequest(headers: Record<string, unknown>, rawBody: string, now = Date.now()): boolean {
    if (env.SEPAY_WEBHOOK_SECRET) {
        const signature = String(headers['x-sepay-signature'] ?? '');
        const timestamp = String(headers['x-sepay-timestamp'] ?? '');
        if (!/^\d{9,11}$/.test(timestamp) || Math.abs(now / 1000 - Number(timestamp)) > 300) return false;
        const expected = `sha256=${crypto.createHmac('sha256', env.SEPAY_WEBHOOK_SECRET).update(`${timestamp}.${rawBody}`).digest('hex')}`;
        return sameText(signature, expected);
    }
    if (env.SEPAY_API_KEY) return sameText(String(headers.authorization ?? ''), `Apikey ${env.SEPAY_API_KEY}`);
    return false;
}

export function sepayConfigured(): boolean {
    return Boolean(env.SEPAY_WEBHOOK_SECRET || env.SEPAY_API_KEY);
}
