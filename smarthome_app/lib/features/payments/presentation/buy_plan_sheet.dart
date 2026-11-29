import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/utils/app_error_mapper.dart';
import '../../../core/utils/time_format.dart';
import '../data/payment_models.dart';
import '../providers/payments_providers.dart';

/// What buying [PaymentPlan] does to the account's plan (the server applies
/// the same rules, docs/architecture/payments.md).
enum PlanPurchase {
  /// The plan in use: more time after its current end.
  renew,

  /// A higher plan than the paid one in use: starts now, the time left is converted.
  upgrade,

  /// No paid plan in use.
  buy,
}

/// Chooses 1 or 12 months of [plan], creates the order, opens the checkout.
/// Opened above the tab bar (root navigator), so its button is never hidden.
Future<void> showBuyPlanSheet(
  BuildContext context,
  PaymentPlan plan, {
  required PlanPurchase purchase,
  String? currentPlanName,
  DateTime? currentEndsAt,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _BuyPlanSheet(
      plan: plan,
      purchase: purchase,
      currentPlanName: currentPlanName,
      currentEndsAt: currentEndsAt,
    ),
  );
}

class _BuyPlanSheet extends ConsumerStatefulWidget {
  const _BuyPlanSheet({required this.plan, required this.purchase, this.currentPlanName, this.currentEndsAt});

  final PaymentPlan plan;
  final PlanPurchase purchase;
  final String? currentPlanName;
  final DateTime? currentEndsAt;

  @override
  ConsumerState<_BuyPlanSheet> createState() => _BuyPlanSheetState();
}

class _BuyPlanSheetState extends ConsumerState<_BuyPlanSheet> {
  late int _months = widget.plan.prices.first.months;
  bool _busy = false;
  String? _error;

  PlanPrice get _price => widget.plan.prices.firstWhere((price) => price.months == _months);

  Future<void> _buy() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final order = await ref.read(paymentsApiProvider).createOrder(planCode: widget.plan.code, months: _months);
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      router.push(AppRoutes.paymentCheckoutOf(order.code));
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = AppErrorMapper.mapError(error);
        });
      }
    }
  }

  String get _title => switch (widget.purchase) {
        PlanPurchase.renew => 'Gia hạn gói ${widget.plan.name}',
        PlanPurchase.upgrade => 'Nâng cấp lên gói ${widget.plan.name}',
        PlanPurchase.buy => 'Mua gói ${widget.plan.name}',
      };

  String get _effect {
    final current = widget.currentPlanName ?? 'hiện tại';
    final end = widget.currentEndsAt;
    return switch (widget.purchase) {
      PlanPurchase.renew => end == null
          ? 'Thời gian mua thêm được cộng nối tiếp vào gói đang dùng.'
          : 'Thời gian mua thêm được cộng nối tiếp sau ngày ${TimeFormat.date(end)}.',
      PlanPurchase.upgrade => 'Gói ${widget.plan.name} có hiệu lực ngay khi thanh toán được xác nhận. Thời gian còn lại '
          'của gói $current được quy đổi theo giá thành thêm ngày dùng gói ${widget.plan.name}.',
      PlanPurchase.buy => 'Gói có hiệu lực ngay khi thanh toán được xác nhận.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final monthly = plan.prices.where((price) => price.months == 1).firstOrNull?.amount ?? 0;
    final muted = context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceVariant);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_title, style: context.textTheme.titleLarge),
              const SizedBox(height: AppSpacing.xs),
              Text('${formatThousands(plan.monthlyTokens)} token/tháng · khoảng '
                  '${formatThousands(plan.monthlyTokens ~/ 2500)} lượt hỏi', style: muted),
              const SizedBox(height: AppSpacing.md),
              for (final price in plan.prices)
                _DurationTile(
                  price: price,
                  saving: price.months == 12 && monthly > 0 ? monthly * 12 - price.amount : 0,
                  selected: price.months == _months,
                  onTap: _busy ? null : () => setState(() => _months = price.months),
                ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.info, size: 16, color: context.colorScheme.onSurfaceVariant),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: Text(_effect, style: muted)),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(_error!, style: TextStyle(color: context.colorScheme.error)),
              ],
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: _busy ? null : _buy,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('Tiếp tục thanh toán · ${formatVnd(_price.amount)}'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One duration to pick: "1 tháng · 99.000đ", "12 tháng · tiết kiệm 198.000đ".
class _DurationTile extends StatelessWidget {
  const _DurationTile({required this.price, required this.saving, required this.selected, required this.onTap});

  final PlanPrice price;
  final int saving;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: selected ? scheme.primary.withValues(alpha: 0.08) : Colors.transparent,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.smMd),
            child: Row(
              children: [
                Icon(
                  selected ? LucideIcons.checkCircle2 : LucideIcons.circle,
                  color: selected ? scheme.primary : scheme.outline,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(price.months == 12 ? '12 tháng' : '1 tháng', style: context.textTheme.titleSmall),
                      if (saving > 0)
                        Text(
                          'Tiết kiệm ${formatVnd(saving)}',
                          style: context.textTheme.bodySmall?.copyWith(color: context.neu.successColor),
                        ),
                    ],
                  ),
                ),
                Text(formatVnd(price.amount), style: context.textTheme.titleMedium),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
