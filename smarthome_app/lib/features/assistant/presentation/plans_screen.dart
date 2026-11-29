import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/utils/app_error_mapper.dart';
import '../../../core/utils/time_format.dart';
import '../../../core/widgets/widgets.dart';
import '../../payments/data/payment_models.dart';
import '../../payments/presentation/buy_plan_sheet.dart';
import '../../payments/providers/payments_providers.dart';
import '../data/assistant_models.dart';
import '../providers/assistant_providers.dart';

/// "Gói dịch vụ": the assistant's monthly allowance, the plans to buy and the
/// payment history. Only the assistant is limited; controlling devices and
/// alerts are always free. While a paid plan runs it can be renewed or
/// upgraded; the lower plans are dimmed, with nothing to tap.
class PlansScreen extends ConsumerWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(assistantUsageProvider);
    final options = ref.watch(paymentOptionsProvider).valueOrNull;
    final orders = ref.watch(paymentOrdersProvider).valueOrNull ?? const <PaymentOrder>[];
    return PageScaffold(
      scrollable: false,
      appBar: AppBar(title: const Text('Gói dịch vụ')),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(assistantUsageProvider)
            ..invalidate(paymentOptionsProvider)
            ..invalidate(paymentOrdersProvider);
          try {
            await ref.read(assistantUsageProvider.future);
          } catch (_) {}
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 120),
          children: usage.when(
            loading: () => const [SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))],
            error: (error, _) => [
              EmptyState(
                icon: LucideIcons.alertTriangle,
                title: 'Không tải được gói dịch vụ',
                description: AppErrorMapper.mapError(error),
                actionText: 'Thử lại',
                onActionTap: () => ref.invalidate(assistantUsageProvider),
              ),
            ],
            data: (data) => [
              _UsageCard(usage: data),
              const SizedBox(height: AppSpacing.lg),
              for (final plan in data.plans) _planCard(context, data, options, plan),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Giới hạn chỉ áp dụng cho trợ lý. Điều khiển thiết bị trên ứng dụng và cảnh báo an toàn luôn miễn phí.',
                style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
              if (orders.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text('Lịch sử thanh toán', style: context.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.sm),
                for (final order in orders) _OrderTile(order: order),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A paid plan is in use (it has an end).
bool _paidPlanRuns(AssistantUsage usage) => usage.expiresAt != null && usage.plan.priceVnd > 0;

/// Below the paid plan in use: not sold until that one ends (the server refuses it too).
bool _belowPaidPlan(AssistantUsage usage, AssistantPlan plan) =>
    _paidPlanRuns(usage) && plan.priceVnd > 0 && plan.priceVnd < usage.plan.priceVnd;

/// What buying [plan] does now; null when it cannot be bought.
PlanPurchase? _purchaseOf(AssistantUsage usage, AssistantPlan plan, PaymentOptions? options) {
  if (plan.priceVnd == 0 || _belowPaidPlan(usage, plan) || _purchasable(options, plan.code) == null) return null;
  if (plan.code == usage.plan.code) return PlanPurchase.renew;
  return _paidPlanRuns(usage) ? PlanPurchase.upgrade : PlanPurchase.buy;
}

Widget _planCard(BuildContext context, AssistantUsage usage, PaymentOptions? options, AssistantPlan plan) {
  final purchase = _purchaseOf(usage, plan, options);
  return _PlanCard(
    plan: plan,
    current: plan.code == usage.plan.code,
    locked: _belowPaidPlan(usage, plan),
    purchase: purchase,
    onBuy: purchase == null
        ? null
        : () => showBuyPlanSheet(
              context,
              _purchasable(options, plan.code)!,
              purchase: purchase,
              currentPlanName: usage.plan.name,
              currentEndsAt: usage.expiresAt,
            ),
  );
}

PaymentPlan? _purchasable(PaymentOptions? options, String code) {
  if (options == null || !options.available) return null;
  for (final plan in options.plans) {
    if (plan.code == code) return plan;
  }
  return null;
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order});

  final PaymentOrder order;

  static const _labels = {
    'pending': 'Chờ thanh toán',
    'reported': 'Chờ kế toán xác nhận',
    'review': 'Thiếu tiền',
    'expired': 'Hết hạn',
    'paid': 'Đã thanh toán',
    'cancelled': 'Đã hủy',
  };

  @override
  Widget build(BuildContext context) {
    final color = order.paid
        ? context.neu.successColor
        : order.open
            ? context.neu.warningColor
            : context.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: NeuCard(
        padding: EdgeInsets.zero,
        child: ListTile(
          leading: Icon(LucideIcons.receipt, color: color),
          title: Text('Gói ${order.planName} · ${order.months} tháng · ${formatVnd(order.amount)}'),
          subtitle: Text([
            _labels[order.status] ?? order.status,
            if (order.createdAt != null) TimeFormat.dateTime(order.createdAt!),
            if (order.staffNote != null) 'Lý do: ${order.staffNote}',
          ].join(' · ')),
          trailing: order.open || order.status == 'expired' ? const Icon(LucideIcons.chevronRight) : null,
          onTap: order.open || order.status == 'expired' ? () => context.push(AppRoutes.paymentCheckoutOf(order.code)) : null,
        ),
      ),
    );
  }
}

class _UsageCard extends StatelessWidget {
  const _UsageCard({required this.usage});

  final AssistantUsage usage;

  @override
  Widget build(BuildContext context) {
    final muted = context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceVariant);
    return NeuCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.sparkles, color: context.colorScheme.primary),
              const SizedBox(width: AppSpacing.sm),
              Text('Gói ${usage.plan.name}', style: context.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: usage.usedFraction, minHeight: 8),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Đã dùng ${formatThousands(usage.usedTokens)} / ${formatThousands(usage.plan.monthlyTokens)} token tháng này', style: muted),
          if (usage.resetsAt != null)
            Text('Làm mới vào ${TimeFormat.dateTime(usage.resetsAt!)}', style: muted),
          if (usage.expiresAt != null)
            Text(
              'Gói hiện tại hết hạn ${TimeFormat.dateTime(usage.expiresAt!)}',
              style: usage.expiresAt!.difference(DateTime.now()) < const Duration(days: 3)
                  ? muted?.copyWith(color: context.neu.warningColor, fontWeight: FontWeight.w600)
                  : muted,
            ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.current, required this.locked, this.purchase, this.onBuy});

  final AssistantPlan plan;
  final bool current;

  /// Below the paid plan in use: shown for comparison, nothing to tap.
  final bool locked;

  /// Renew, upgrade or buy; null: no button.
  final PlanPurchase? purchase;
  final VoidCallback? onBuy;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final card = NeuCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(plan.priceVnd == 0 ? LucideIcons.zap : LucideIcons.crown, color: scheme.primary),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(plan.name, style: context.textTheme.titleSmall),
                        if (current) const _CurrentBadge(),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatThousands(plan.monthlyTokens)} token/tháng · khoảng ${formatThousands(plan.approximateTurns)} lượt hỏi',
                      style: context.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(plan.priceVnd == 0 ? 'Miễn phí' : '${formatVnd(plan.priceVnd)}/tháng', style: context.textTheme.labelLarge),
            ],
          ),
          if (purchase != null) ...[
            const SizedBox(height: AppSpacing.smMd),
            Align(
              alignment: Alignment.centerRight,
              child: purchase == PlanPurchase.renew
                  ? FilledButton.tonal(onPressed: onBuy, child: const Text('Gia hạn'))
                  : FilledButton(
                      onPressed: onBuy,
                      child: Text(purchase == PlanPurchase.upgrade ? 'Nâng cấp' : 'Mua gói'),
                    ),
            ),
          ],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
      child: locked ? Opacity(opacity: 0.45, child: card) : card,
    );
  }
}

/// "Đang dùng" next to the plan's name.
class _CurrentBadge extends StatelessWidget {
  const _CurrentBadge();

  @override
  Widget build(BuildContext context) {
    final primary = context.colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        'Đang dùng',
        style: context.textTheme.labelSmall?.copyWith(color: primary, fontWeight: FontWeight.w600),
      ),
    );
  }
}
