-- "Tôi đã chuyển khoản" (docs/architecture/payments.md): without SePay, the
-- customer says the transfer is made and staff look for the order code in the
-- bank's incoming transfers, then confirm or cancel the order.
-- The test mode is gone; paid_via 'mock' stays readable for the orders it paid
-- before (they are not revenue).
ALTER TABLE public.payment_orders
    -- When the customer reported the transfer; null = not reported. A reported
    -- order waits for staff: it does not expire, a new order does not replace
    -- it, and the customer cannot cancel it.
    ADD COLUMN reported_at timestamp with time zone,
    -- Why staff cancelled the order, shown to the customer.
    ADD COLUMN staff_note text CHECK (staff_note IS NULL OR length(staff_note) <= 300),
    -- The plan the payment went to: the order's plan, or the higher plan the
    -- account already had (the payment then lengthened that plan).
    ADD COLUMN applied_plan_code text REFERENCES public.assistant_plans(code);

UPDATE public.payment_orders SET applied_plan_code = plan_code WHERE status = 'paid';

-- The Console's "Chờ xác nhận" list.
CREATE INDEX idx_payment_orders_reported ON public.payment_orders (reported_at)
    WHERE reported_at IS NOT NULL AND status IN ('pending', 'review');
