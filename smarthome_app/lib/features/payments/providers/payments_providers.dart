import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../assistant/providers/assistant_providers.dart';
import '../data/payment_models.dart';
import '../data/payments_api.dart';

final paymentsApiProvider = Provider.autoDispose<PaymentsApi>((ref) => PaymentsApi(ref.watch(dioProvider)));

/// The plans the account can buy now. They depend on the plan in use (no
/// lower plan while a paid one runs), so they load again whenever that plan
/// or its end changes: a payment, a gift, an expiry (all refresh the usage).
final paymentOptionsProvider = FutureProvider.autoDispose<PaymentOptions>((ref) {
  ref.watch(assistantUsageProvider.select((usage) => (usage.valueOrNull?.plan.code, usage.valueOrNull?.expiresAt)));
  return ref.watch(paymentsApiProvider).options();
});

/// The account's recent orders (Gói dịch vụ → Lịch sử thanh toán).
final paymentOrdersProvider =
    FutureProvider.autoDispose<List<PaymentOrder>>((ref) => ref.watch(paymentsApiProvider).orders());
