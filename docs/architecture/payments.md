# Payments ("Gói dịch vụ" → Thanh toán)

Status: phase C implemented 2026-11-22 (schema **210**); "Tôi đã chuyển
khoản", no test mode and no lower plans while a paid one runs since
2026-11-29 (schema **216**). Buys the assistant plans of
docs/architecture/assistant.md; no other feature depends on a plan.

## How money moves

```
app ─ POST /payments/orders {plan_code, months} ─▶ Gateway prices it (assistant_plans), code SHxxxxxxxx, 15 min
app ◀─ VietQR (built by the Gateway) + account, amount, note = code
user's banking app ── transfer (note = code) ──▶ receiving bank account
then one of:
  SePay (watches that account) ── POST /payments/sepay/webhook (HMAC or API key) ─▶ Gateway   (automatic)
  app "Tôi đã chuyển khoản" ── POST /payments/orders/:code/report ─▶ order waits for staff;
      staff find the code in the bank's incoming transfers ── Admin Console → Thanh toán → Chờ xác nhận → Xác nhận
Gateway: transaction stored once → order found by code → paid → account_plans extended
         → `payment_updated` to the open apps (the app also polls the order every 4 s) and a push
         → a line in the assistant's memory, so the next chat knows the plan changed
```

Two places start an order: Cá nhân → Gói dịch vụ (sheet, then the checkout
screen) and the assistant chat (after the user taps "Xác nhận" on a plan
offer; the QR, "Tôi đã chuyển khoản" and every status change appear in the
conversation, see docs/architecture/assistant.md → Plans in the chat). Both
call the same API.

No payment gateway, no fee: VietQR (NAPAS 247 EMVCo payload, CRC-16) is
generated locally (`modules/payments/vietqr.ts`, tested byte for byte against
published examples). SePay is optional: without it every payment is
confirmed by staff. SePay FREE reports up to 50 transactions a month (more
are billed; the Console and the CLI show the count and the Gateway logs a
warning near it).

## Settings (root `.env`)

| Setting | Meaning |
|---|---|
| `PAYMENT_MODE` | `bank` (compose default) or `off` (payments hidden). There is no test mode: a QR is always a real VietQR to the account below. |
| `PAYMENT_BANK_BIN` | NAPAS BIN of the receiving bank, e.g. 970422 MBBank, 970436 Vietcombank, 970415 VietinBank, 970418 BIDV, 970405 Agribank, 970407 Techcombank, 970416 ACB, 970423 TPBank |
| `PAYMENT_BANK_ACCOUNT` | the receiving account number |
| `PAYMENT_ACCOUNT_NAME`, `PAYMENT_BANK_NAME` | shown under the QR |
| `SEPAY_WEBHOOK_SECRET` or `SEPAY_API_KEY` | optional, automatic confirmation |

Without BIN and account, `bank` means off: the app says "Thanh toán chưa được
bật" and the Gateway logs it at start. SePay: webhook URL
`https://<api hostname>/payments/sepay/webhook`, JSON, and either
**HMAC-SHA256** (`SEPAY_WEBHOOK_SECRET`; headers `X-SePay-Signature:
sha256=<hex of HMAC(timestamp + "." + raw body)>`, `X-SePay-Timestamp`, ±5
minutes) or **API Key** (`SEPAY_API_KEY`; `Authorization: Apikey <key>`).

## Rules

- **Price from the server only**: `assistant_plans.price_vnd` (1 month) and
  `price_12m_vnd` (12 months = 10 × monthly). A client amount is ignored.
- **One open QR per account**: a new order cancels the unpaid one, except an
  order reported as paid (below).
- **Code** `SH` + 8 symbols from 32 (no 0/O/1/I): 40 random bits, found in a
  bank note even with dots, lower case or spaces added.
- **"Tôi đã chuyển khoản"** (`reported_at`): the customer says the money is
  sent. The order then waits for staff: it no longer expires, the customer
  can no longer cancel it, and no new order is made for the account until
  staff confirm or cancel it. Saying it twice changes nothing. Staff confirm
  only once they see the money (the code in the transfer's note, the amount)
  in the bank's incoming transfers; a cancellation carries a reason
  (`staff_note`) that the customer reads in the app, the chat and a push.
  A part payment ends the report: the customer sends the rest and reports
  again.
- **No lower plan while a paid plan runs**: the same plan renews, a higher
  one upgrades, a cheaper one is not sold (`409 PAYMENT_PLAN_LOWER`: "Bạn
  đang dùng gói Nâng cao đến …. Gói thấp hơn mua được sau ngày đó."), not
  listed by `/payments/options`, not offered by the assistant and not given
  by staff (`409 PLAN_GIFT_LOWER`). Once the plan ends, every plan is sold.
- **Matching** a notification: incoming (`transferType: in`), to the
  configured account (`accountNumber` or `subAccount`), code in `code` or the
  note. Every notification is stored once in `payment_transactions`
  (`UNIQUE (provider, provider_ref)`), so SePay retries are harmless.
  Outcomes: `paid`, `partial`, `already_paid`, `unmatched`, `other_account`,
  `outgoing`.
- **Part payments add up** (`received_vnd`; status `review`, the QR asks for
  the rest). **Late transfers are honoured**: the 15 minutes only retire the
  QR; money that arrives for an expired or replaced order still pays it.
- **Plan time** (`account_plans`, one row per account): the same plan
  continues from its current end (+1 or +12 calendar months); a higher plan
  starts now and the unused time of the old one is converted at the two
  monthly prices (seconds × old price / new price). Money that still arrives
  for a cheaper plan (an old, replaced order) never replaces the higher plan:
  that plan gets longer by what the money is worth at its price (1 month of
  Cơ bản ≈ 15 days of Nâng cao); the order records the plan it went to
  (`applied_plan_code`). Expired → free plan.
- **Records are kept** (orders and transactions are bookkeeping; deleting an
  account removes its orders, its transactions stay unlinked). Paid orders
  with `paid_via = 'mock'` come from the test mode removed in schema 216 and
  are not counted as revenue.
- **Reminders**: 3 days and 1 day before a paid plan ends, and once it has
  ended, as a snackbar in the open app and a push notification that opens the
  chat with a renewal offer (docs/architecture/push.md).

## Confirmation by staff

Admin Console → **Thanh toán** (docs/architecture/admin.md), tabs:

| Tab | What |
|---|---|
| **Chờ xác nhận** (first) | orders the customer reported, oldest report first, refreshed every 30 s; the code can be copied to search the bank app |
| Thiếu tiền | part paid, not reported again yet |
| Đang chờ (7 ngày) | QR shown, nothing reported yet |
| Đã trả | paid orders |
| Tiền chưa khớp (30 ngày) | SePay transfers no order matched |

**Xác nhận tiền** records the amount actually received (default: what is
left; less makes the order "Thiếu tiền") and activates the plan when it is
complete. **Hủy** asks for the reason the customer will read. Both write the
change to `admin_audit_log` with the staff member and need `payments.manage`.
The overview shows how many orders wait for confirmation.

The same from the Gateway container:

```powershell
docker compose exec api-gateway node dist/tools/payments.js list
docker compose exec api-gateway node dist/tools/payments.js confirm SHABCD2345 [amount]
docker compose exec api-gateway node dist/tools/payments.js cancel SHABCD2345 [lý do cho khách]
```

`list`: orders waiting (reported first, then the last 7 days), transfers
without a payable order (30 days), SePay transactions this month. The CLI
writes to the same log (actor `cli`).

## API

| Route | Notes |
|---|---|
| `GET /payments/options` | mode, availability, the plans this account can buy now with 1/12-month prices |
| `POST /payments/orders` `{plan_code, months: 1|12}` | 10/hour; returns the order with `transfer` (bank, account, amount, note, `qr`); 409 `PAYMENT_PLAN_LOWER`, `PAYMENT_ORDER_REPORTED` |
| `GET /payments/orders` | last 20 (cancelled ones only when staff cancelled them) |
| `GET /payments/orders/:code` | the app polls it; status `pending` · `reported` · `expired` · `review` · `paid` · `cancelled`; `reported_at`, `applied_plan`, `staff_note` |
| `POST /payments/orders/:code/report` | "Tôi đã chuyển khoản"; 10/minute |
| `POST /payments/orders/:code/cancel` | pending and not reported only |
| `POST /payments/sepay/webhook` | SePay only; answers `{"success": true}` |
| `GET /admin/payments?tab=reported|review|pending|paid|unmatched` | the Console's list (`payments.view`) |
| `POST /admin/payments/:code/confirm` `{amount_vnd?, reason}` · `/cancel` `{reason}` | `payments.manage`; the cancel reason is shown to the customer |

## Testing without spending

1. Put your own account in the root `.env` (BIN, account number, holder,
   bank name) and rebuild the Gateway. The QR is real: any banking app shows
   your account, the amount and the code; nothing has to be transferred.
2. In the app (chat or Gói dịch vụ): create an order, tap "Tôi đã chuyển
   khoản", then in the Admin Console → Thanh toán → Chờ xác nhận press
   "Xác nhận tiền". Within 4 seconds the app and the chat say the plan is
   active (a push when the app is closed). "Hủy" with a reason shows that
   reason to the customer.
3. Automatic confirmation: SePay **Test mode** (a webhook to the tunnel URL,
   simulated transactions), then one real 10.000đ transfer.

## Tests

- `test/vietqr.test.ts`: CRC check value, payloads equal to published VietQR
  examples, order codes and finding them in bank notes.
- `test/payments.test.ts`: server pricing, QR content, HMAC (forged, replayed,
  valid), retried webhook, part and late payments, unmatched / other account /
  outgoing, renew and upgrade time, "Tôi đã chuyển khoản" (no expiry, no
  cancel, no new order, staff confirm, part payment, staff cancel with the
  reason the customer reads), no lower plan while a higher one runs and late
  money for one lengthening the higher plan, API key, disabled webhook,
  payments off, the payment lines in the assistant memory.
- `test/admin.test.ts`: confirm and cancel with a reason, the "Chờ xác nhận"
  tab, no lower gift. `test/push.test.ts`: paid, part paid, cancelled by staff.
- App: `test/payment_models_test.dart`, `test/assistant_models_test.dart` (chat messages).
