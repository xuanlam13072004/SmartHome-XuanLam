import './setup-env';
import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { env } from '../src/config/env';
import { readHistory } from '../src/modules/assistant/memory';
import assistantRoutes from '../src/modules/assistant/routes';
import paymentRoutes from '../src/modules/payments/routes';
import { cancelOrderByStaff, confirmOrderManually } from '../src/modules/payments/service';
import { REDIS_CHANNELS } from '../../shared/constants';
import { createTestDatabase, skipWithoutDatabase, TestDatabase } from './helpers/testDatabase';
import { buildTestApp, recordPublishes, signUp, SignedInUser } from './helpers/testApp';

let db: TestDatabase;
let app: FastifyInstance;

const SECRET = 'sepay-test-secret';

const order = (user: SignedInUser, plan = 'basic', months = 1) =>
    app.inject({ method: 'POST', url: '/payments/orders', headers: user.headers, payload: { plan_code: plan, months } });

function sepay(payload: object, options: { secret?: string; timestamp?: number } = {}) {
    const body = JSON.stringify(payload);
    const timestamp = String(options.timestamp ?? Math.floor(Date.now() / 1000));
    const signature = `sha256=${crypto.createHmac('sha256', options.secret ?? SECRET).update(`${timestamp}.${body}`).digest('hex')}`;
    return app.inject({
        method: 'POST', url: '/payments/sepay/webhook', payload: body,
        headers: { 'content-type': 'application/json', 'x-sepay-signature': signature, 'x-sepay-timestamp': timestamp },
    });
}

let transaction = 1000;
const transfer = (amount: number, content: string, extra: object = {}) => ({
    id: ++transaction, gateway: 'MBBank', transactionDate: '2026-11-22 11:20:05', accountNumber: '0123456789',
    code: null, content, transferType: 'in', transferAmount: amount, accumulated: 0, subAccount: null,
    referenceCode: `FT${transaction}`, description: '', ...extra,
});

async function planOf(accountId: string) {
    return (await db.pool.query('SELECT plan_code, expires_at FROM account_plans WHERE account_id = $1', [accountId])).rows[0];
}

const days = (from: Date, to: Date) => (new Date(to).getTime() - from.getTime()) / 86400_000;

test.describe('payments', { skip: skipWithoutDatabase }, () => {
    test.before(async () => {
        db = await createTestDatabase();
        app = await buildTestApp(db.pool, [paymentRoutes, assistantRoutes]);
    });
    test.after(async () => {
        await app?.close();
        await db?.drop();
    });
    test.beforeEach(() => {
        Object.assign(env, {
            PAYMENT_MODE: 'bank', PAYMENT_BANK_BIN: '970422', PAYMENT_BANK_ACCOUNT: '0123456789',
            PAYMENT_ACCOUNT_NAME: 'NGUYEN XUAN LAM', PAYMENT_BANK_NAME: 'MBBank', SEPAY_WEBHOOK_SECRET: SECRET, SEPAY_API_KEY: '',
        });
    });

    test('an order is priced by the server and carries a VietQR for the exact amount', async () => {
        const user = await signUp(app);
        const options = (await app.inject({ method: 'GET', url: '/payments/options', headers: user.headers })).json();
        assert.equal(options.mode, 'bank');
        assert.deepEqual(options.plans.map((plan: any) => [plan.code, plan.prices.map((price: any) => price.amount_vnd)]),
            [['basic', [49000, 490000]], ['pro', [99000, 990000]]]);

        const created = await order(user, 'pro', 12);
        assert.equal(created.statusCode, 200, created.body);
        const view = created.json().order;
        assert.match(view.code, /^SH[A-HJ-NP-Z2-9]{8}$/);
        assert.equal(view.amount_vnd, 990000);
        assert.equal(view.status, 'pending');
        assert.equal(view.transfer.amount_vnd, 990000);
        assert.equal(view.transfer.note, view.code);
        assert.match(view.transfer.qr, new RegExp(`^000201010212.*5406990000.*0810${view.code}6304[0-9A-F]{4}$`));

        assert.equal((await order(user, 'free')).json().error.code, 'PAYMENT_PLAN_INVALID');
        const forged = await app.inject({
            method: 'POST', url: '/payments/orders', headers: user.headers, payload: { plan_code: 'basic', months: 1, amount_vnd: 1 },
        });
        assert.equal(forged.json().order.amount_vnd, 49000, 'a client amount is ignored');

        const orders = (await app.inject({ method: 'GET', url: '/payments/orders', headers: user.headers })).json().orders;
        assert.deepEqual(orders.map((item: any) => item.status), ['pending'], 'a new order replaces the unpaid one');
    });

    test('a signed SePay transfer pays the order once and activates the plan', async () => {
        const user = await signUp(app);
        const published = recordPublishes(app);
        const code = (await order(user, 'basic', 1)).json().order.code;

        const forged = await sepay(transfer(49000, `NGUYEN VAN A ${code}`), { secret: 'wrong' });
        assert.equal(forged.statusCode, 401);
        const stale = await sepay(transfer(49000, code), { timestamp: Math.floor(Date.now() / 1000) - 600 });
        assert.equal(stale.statusCode, 401, 'replays older than 5 minutes are refused');
        assert.equal(await planOf(user.id), undefined);

        const payload = transfer(49000, `MBVCB.123.${code.toLowerCase()}.CT tu 0987`);
        const paid = await sepay(payload);
        assert.equal(paid.statusCode, 200, paid.body);
        assert.deepEqual(paid.json(), { success: true });
        const plan = await planOf(user.id);
        assert.equal(plan.plan_code, 'basic');
        assert.ok(days(new Date(), plan.expires_at) > 27 && days(new Date(), plan.expires_at) < 32);

        const status = (await app.inject({ method: 'GET', url: `/payments/orders/${code}`, headers: user.headers })).json().order;
        assert.equal(status.status, 'paid');
        assert.equal(status.paid_via, 'sepay');
        assert.equal(status.transfer, null);
        const usage = (await app.inject({ method: 'GET', url: '/assistant/usage', headers: user.headers })).json();
        assert.equal(usage.plan.code, 'basic');
        assert.equal(usage.plan.monthly_tokens, 1500000);
        const event = published.find(item => item.channel === REDIS_CHANNELS.ACCOUNT_EVENT && item.payload.event === 'payment_updated');
        assert.equal(event?.payload.data.order.status, 'paid');
        const remembered = (await readHistory(app, user.id)).at(-1);
        assert.equal(remembered?.role, 'model');
        assert.match(remembered?.text ?? '', new RegExp(`^Đã nhận 49\\.000đ cho đơn ${code}\\. Gói Cơ bản đã kích hoạt đến \\d{2}/\\d{2}/\\d{4}\\.$`),
            'the assistant knows about the payment in the next chat');

        // SePay retries the same notification: nothing changes.
        assert.equal((await sepay(payload)).statusCode, 200);
        assert.equal(new Date((await planOf(user.id)).expires_at).getTime(), new Date(plan.expires_at).getTime());
        const outcomes = (await db.pool.query(
            'SELECT outcome FROM payment_transactions WHERE content ILIKE $1', [`%${code}%`],
        )).rows.map(row => row.outcome);
        assert.deepEqual(outcomes, ['paid']);
    });

    test('part payments add up; late transfers count; strangers and other accounts are recorded only', async () => {
        const user = await signUp(app);
        const code = (await order(user, 'basic', 1)).json().order.code;
        await sepay(transfer(20000, code));
        const partial = (await app.inject({ method: 'GET', url: `/payments/orders/${code}`, headers: user.headers })).json().order;
        assert.equal(partial.status, 'review');
        assert.equal(partial.transfer.amount_vnd, 29000, 'the QR asks only for the rest');
        await db.pool.query(`UPDATE payment_orders SET expires_at = NOW() - interval '1 hour' WHERE code = $1`, [code]);
        await sepay(transfer(29000, `${code} phan con lai`));
        assert.equal((await planOf(user.id)).plan_code, 'basic');

        await sepay(transfer(49000, 'SHZZZZZZZZ khong co don nay'));
        await sepay(transfer(49000, code, { accountNumber: '999999' }));
        await sepay(transfer(49000, code, { transferType: 'out' }));
        await sepay(transfer(49000, code));
        const rows = (await db.pool.query(
            `SELECT outcome FROM payment_transactions WHERE provider_ref::int > $1 ORDER BY provider_ref::int`, [transaction - 4],
        )).rows.map(row => row.outcome);
        assert.deepEqual(rows, ['unmatched', 'other_account', 'outgoing', 'already_paid']);
    });

    test('renewing extends; switching plans converts the unused time', async () => {
        const user = await signUp(app);
        const pay = async (plan: string, months: number) => {
            const code = (await order(user, plan, months)).json().order.code;
            const amount = months === 12 ? (plan === 'basic' ? 490000 : 990000) : (plan === 'basic' ? 49000 : 99000);
            assert.equal((await sepay(transfer(amount, code))).statusCode, 200);
        };
        await pay('basic', 1);
        const first = new Date((await planOf(user.id)).expires_at);
        await pay('basic', 1);
        const renewed = new Date((await planOf(user.id)).expires_at);
        assert.ok(days(first, renewed) >= 28 && days(first, renewed) <= 31, 'the same plan continues from its end');

        const remaining = days(new Date(), renewed);
        await pay('pro', 1);
        const upgraded = await planOf(user.id);
        assert.equal(upgraded.plan_code, 'pro');
        const expected = 30 + remaining * 49000 / 99000;
        assert.ok(Math.abs(days(new Date(), upgraded.expires_at) - expected) < 2.5, `about ${expected.toFixed(1)} days`);
    });

    test('"Tôi đã chuyển khoản": the order waits for staff, who confirm it or cancel it with a reason', async () => {
        const user = await signUp(app);
        const published = recordPublishes(app);
        const report = (code: string, who = user) =>
            app.inject({ method: 'POST', url: `/payments/orders/${code}/report`, headers: who.headers });
        const get = async (code: string, who = user) =>
            (await app.inject({ method: 'GET', url: `/payments/orders/${code}`, headers: who.headers })).json().order;

        const created = (await order(user, 'pro', 1)).json().order;
        assert.equal(created.status, 'pending');
        assert.equal(created.reported_at, null);
        const reported = await report(created.code);
        assert.equal(reported.statusCode, 200, reported.body);
        const view = reported.json().order;
        assert.equal(view.status, 'reported');
        assert.ok(view.reported_at);
        assert.ok(view.transfer, 'the transfer details stay at hand');
        assert.equal((await report(created.code)).json().order.reported_at, view.reported_at, 'saying it again changes nothing');
        assert.ok(published.some(item => item.payload.event === 'payment_updated' && item.payload.data.order.status === 'reported'),
            'the other open apps are told');

        await db.pool.query(`UPDATE payment_orders SET expires_at = NOW() - interval '1 hour' WHERE code = $1`, [created.code]);
        assert.equal((await get(created.code)).status, 'reported', 'a reported order does not expire');
        const cancel = await app.inject({ method: 'POST', url: `/payments/orders/${created.code}/cancel`, headers: user.headers });
        assert.equal(cancel.json().error.code, 'PAYMENT_ORDER_REPORTED', 'staff decide now');
        assert.equal((await order(user, 'basic', 1)).json().error.code, 'PAYMENT_ORDER_REPORTED', 'no new order meanwhile');
        const stranger = await signUp(app);
        assert.equal((await report(created.code, stranger)).statusCode, 404, 'orders are private');

        const confirmed = await confirmOrderManually(app, created.code);
        assert.equal(confirmed.outcome, 'paid');
        assert.equal(confirmed.order?.paid_via, 'manual');
        assert.equal(confirmed.order?.applied_plan?.code, 'pro');
        assert.equal((await planOf(user.id)).plan_code, 'pro');
        assert.equal((await report(created.code)).json().order.status, 'paid', 'reporting a paid order is harmless');

        // Less money than the price: the report ends; the customer sends the rest and says so again.
        const other = await signUp(app);
        const part = (await order(other, 'basic', 1)).json().order.code;
        await report(part, other);
        const partial = await confirmOrderManually(app, part, 20000);
        assert.equal(partial.order?.status, 'review');
        assert.equal(partial.order?.reported_at, null);
        assert.ok((await report(part, other)).json().order.reported_at);

        const cancelled = await cancelOrderByStaff(app, part, 'Chưa thấy khoản 29.000đ còn thiếu.');
        assert.equal(cancelled?.status, 'cancelled');
        assert.equal(cancelled?.staff_note, 'Chưa thấy khoản 29.000đ còn thiếu.');
        const history = (await app.inject({ method: 'GET', url: '/payments/orders', headers: other.headers })).json().orders;
        assert.equal(history.find((item: any) => item.code === part)?.staff_note, 'Chưa thấy khoản 29.000đ còn thiếu.',
            'the customer sees why');
        assert.match((await readHistory(app, other.id)).at(-1)?.text ?? '', /đã bị hủy\. Lý do: Chưa thấy khoản/);
        assert.ok(published.some(item => item.payload.event === 'payment_updated'
            && item.payload.data.order.code === part && item.payload.data.order.staff_note));
        assert.equal((await report(part, other)).json().error.code, 'PAYMENT_ORDER_NOT_OPEN');

        // An order not reported is still the customer's to cancel.
        const own = (await order(other, 'pro', 1)).json().order.code;
        assert.equal((await app.inject({ method: 'POST', url: `/payments/orders/${own}/cancel`, headers: other.headers })).statusCode, 200);
        assert.equal((await app.inject({ method: 'POST', url: `/payments/orders/${own}/cancel`, headers: other.headers })).statusCode, 409);
        const orders = (await app.inject({ method: 'GET', url: '/payments/orders', headers: other.headers })).json().orders;
        assert.ok(!orders.some((item: any) => item.code === own), 'an order the customer cancelled is not listed');
    });

    test('a lower plan is not sold while a higher one runs; late money for one lengthens the higher plan', async () => {
        const user = await signUp(app);
        const basic = (await order(user, 'basic', 1)).json().order.code;
        const pro = (await order(user, 'pro', 1)).json().order.code;
        await sepay(transfer(99000, pro));
        const before = await planOf(user.id);
        assert.equal(before.plan_code, 'pro');

        const options = (await app.inject({ method: 'GET', url: '/payments/options', headers: user.headers })).json();
        assert.deepEqual(options.plans.map((plan: any) => plan.code), ['pro'], 'only renewing or upgrading is offered');
        const lower = (await order(user, 'basic', 1)).json();
        assert.equal(lower.error.code, 'PAYMENT_PLAN_LOWER');
        assert.match(lower.error.message, /^Bạn đang dùng gói Nâng cao đến \d{2}\/\d{2}\/\d{4}\. Gói thấp hơn mua được sau ngày đó\.$/);
        assert.equal((await order(user, 'pro', 12)).statusCode, 200, 'renewing is allowed');

        // Money still arrives for the basic order the pro one replaced.
        await sepay(transfer(49000, basic));
        const after = await planOf(user.id);
        assert.equal(after.plan_code, 'pro', 'the higher plan keeps going');
        const added = days(new Date(before.expires_at), after.expires_at);
        const expected = 30 * 49000 / 99000;
        assert.ok(Math.abs(added - expected) < 1.5, `about ${expected.toFixed(1)} more days, got ${added.toFixed(1)}`);
        const late = (await app.inject({ method: 'GET', url: `/payments/orders/${basic}`, headers: user.headers })).json().order;
        assert.equal(late.status, 'paid');
        assert.deepEqual(late.applied_plan, { code: 'pro', name: 'Nâng cao' });
        assert.match((await readHistory(app, user.id)).at(-1)?.text ?? '', /đổi thành thêm thời gian gói Nâng cao/);
    });

    test('webhook by API key, webhook off, payments off', async () => {
        const user = await signUp(app);
        env.SEPAY_WEBHOOK_SECRET = '';
        env.SEPAY_API_KEY = 'sepay-api-key';
        const keyed = await app.inject({
            method: 'POST', url: '/payments/sepay/webhook', payload: transfer(10000, 'x'),
            headers: { authorization: 'Apikey sepay-api-key' },
        });
        assert.equal(keyed.statusCode, 200, keyed.body);
        const wrongKey = await app.inject({
            method: 'POST', url: '/payments/sepay/webhook', payload: transfer(10000, 'x'), headers: { authorization: 'Apikey nope' },
        });
        assert.equal(wrongKey.statusCode, 401);
        env.SEPAY_API_KEY = '';
        const disabled = await app.inject({ method: 'POST', url: '/payments/sepay/webhook', payload: transfer(10000, 'x') });
        assert.equal(disabled.statusCode, 503);

        const created = (await order(user, 'basic', 1)).json().order.code;
        assert.equal((await app.inject({ method: 'POST', url: `/payments/orders/${created}/simulate`, headers: user.headers })).statusCode,
            404, 'there is no test payment any more');
        env.PAYMENT_BANK_ACCOUNT = '';
        const options = (await app.inject({ method: 'GET', url: '/payments/options', headers: user.headers })).json();
        assert.equal(options.available, false, 'no receiving account, no payments');
        assert.equal((await order(user, 'basic', 1)).json().error.code, 'PAYMENT_UNAVAILABLE');
        env.PAYMENT_BANK_ACCOUNT = '0123456789';
        env.PAYMENT_MODE = 'off';
        assert.equal((await order(user, 'basic', 1)).json().error.code, 'PAYMENT_UNAVAILABLE');
    });
});
