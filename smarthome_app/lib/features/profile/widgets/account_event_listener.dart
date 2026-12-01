import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_routes.dart';
import '../../../core/utils/time_format.dart';
import '../../../domain/models/ws_events.dart';
import '../../dashboard/providers/devices_provider.dart';
import '../../dashboard/providers/realtime_provider.dart';
import '../../notifications/notification_labels.dart';
import '../../notifications/providers/notification_providers.dart';
import '../../notifications/widgets/safety_alarm.dart';
import '../../sharing/providers/sharing_providers.dart';
import '../../voice/providers/voice_providers.dart';
import '../../assistant/providers/assistant_chat.dart';
import '../../assistant/providers/assistant_providers.dart';
import '../../payments/data/payment_models.dart';
import '../../payments/providers/payments_providers.dart';
import '../../push/push_notifications.dart';
import '../providers/account_providers.dart';

/// Reacts to realtime events anywhere in the app: device warnings (unless
/// their category is muted), fire/gas/smoke alarms on a full screen, messages
/// from the account's automations, sharing invitations, plan reminders, and
/// the badges of the "Cá nhân" tab. It also starts push notifications for the
/// signed-in account, opens the screen of a tapped notification, and checks
/// the live connection when the app comes back from the background.
class AccountEventListener extends ConsumerStatefulWidget {
  const AccountEventListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AccountEventListener> createState() => _AccountEventListenerState();
}

class _AccountEventListenerState extends ConsumerState<AccountEventListener> {
  StreamSubscription<WsEvent>? _subscription;
  StreamSubscription<String>? _pushTaps;
  late final AppLifecycleListener _lifecycle;

  /// Alarms on the alarm screen, newest first.
  final ValueNotifier<List<SafetyAlarm>> _alarms = ValueNotifier(const []);
  bool _alarmShown = false;

  @override
  void initState() {
    super.initState();
    _subscription = ref.read(realtimeRepositoryProvider).eventStream.listen(_onEvent);
    // Back from the background: the connection may have died while the phone
    // slept; check it now rather than at the next ping (up to 30 s later).
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(webSocketClientProvider).wake());
    final push = ref.read(pushNotificationsProvider);
    _pushTaps = push.taps.listen((route) {
      if (mounted) context.push(route);
    });
    unawaited(push.start());
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _pushTaps?.cancel();
    _lifecycle.dispose();
    _alarms.dispose();
    super.dispose();
  }

  void _onEvent(WsEvent event) {
    if (!mounted) return;
    switch (event) {
      case final DeviceEventEvent deviceEvent:
        _onDeviceEvent(deviceEvent);
      case final DeviceAccessEvent access:
        _refreshAccount();
        if (!access.granted) _show('Một thiết bị được chia sẻ với bạn đã bị thu hồi');
      case final AccountNotificationEvent notice when notice.event == 'payment_updated':
        ref
          ..invalidate(paymentOrdersProvider)
          ..invalidate(assistantUsageProvider);
        final order = notice.data['order'] is Map
            ? Map<String, dynamic>.from(notice.data['order'] as Map)
            : const <String, dynamic>{};
        final plan = order['plan'] is Map ? (order['plan'] as Map)['name']?.toString() : null;
        // An order made in the assistant chat is announced there while the chat is open.
        final chat = ref.exists(assistantChatProvider) ? ref.read(assistantChatProvider) : null;
        final inChat = order.isNotEmpty && (chat?.onOrderUpdate(PaymentOrder.fromJson(order)) ?? false);
        if (order['status'] == 'paid' && !(inChat && chat!.onScreen)) {
          _show('Đã kích hoạt gói ${plan ?? 'trợ lý'}', route: AppRoutes.profilePlans);
        }
      case final AccountNotificationEvent notice when notice.event == 'plan_gifted':
        // The company gave days of a plan (Admin Console, docs/architecture/admin.md).
        ref.invalidate(assistantUsageProvider);
        final plan = notice.data['plan'] is Map ? Map<String, dynamic>.from(notice.data['plan'] as Map) : const <String, dynamic>{};
        final until = DateTime.tryParse(notice.data['expires_at']?.toString() ?? '');
        _show(
          'Bạn được tặng gói ${plan['name'] ?? 'trợ lý'}${until == null ? '' : ' đến ${TimeFormat.date(until)}'}',
          route: AppRoutes.profilePlans,
        );
      case final AccountNotificationEvent notice when notice.event == 'plan_expiring' || notice.event == 'plan_expired':
        ref.invalidate(assistantUsageProvider);
        final plan = notice.data['plan'] is Map ? Map<String, dynamic>.from(notice.data['plan'] as Map) : const <String, dynamic>{};
        final name = plan['name']?.toString() ?? 'trợ lý';
        final code = plan['code']?.toString() ?? '';
        final until = DateTime.tryParse(notice.data['expires_at']?.toString() ?? '');
        _show(
          notice.event == 'plan_expired'
              ? 'Gói $name đã hết hạn, tài khoản về gói Miễn phí'
              : 'Gói $name hết hạn ${until == null ? 'sắp tới' : 'ngày ${TimeFormat.date(until)}'}',
          route: code.isEmpty ? AppRoutes.profilePlans : AppRoutes.assistantRenewOf(code),
          actionLabel: 'Gia hạn',
        );
      case final AccountNotificationEvent notice when notice.event == 'notification_created':
        ref.invalidate(badgesProvider);
        final item = notice.data['notification'] is Map
            ? Map<String, dynamic>.from(notice.data['notification'] as Map)
            : const <String, dynamic>{};
        final body = item['body']?.toString() ?? '';
        if (item['kind'] == 'security') {
          ref.invalidate(voiceStateProvider);
          _show(body.isEmpty ? 'Có cảnh báo bảo mật mới' : body, route: AppRoutes.profileVoice);
        } else {
          _show(body.isEmpty ? 'Tự động hóa vừa gửi thông báo' : body, route: AppRoutes.profileNotifications);
        }
      case final AccountNotificationEvent notice:
        _refreshAccount();
        final device = notice.data['device_name']?.toString() ?? 'thiết bị';
        if (notice.event == 'sharing_invite_received') {
          final owner = notice.data['owner_name']?.toString() ?? 'Ai đó';
          _show('$owner mời bạn dùng chung "$device"', route: AppRoutes.profileSharing);
        } else if (notice.event == 'sharing_member_joined') {
          final member = notice.data['member_name']?.toString() ?? 'Một người';
          _show('$member đã chấp nhận lời mời dùng "$device"');
        }
      default:
        break;
    }
  }

  void _refreshAccount() {
    ref.invalidate(accountOverviewProvider);
    ref.invalidate(sharingOverviewProvider);
    ref.invalidate(badgesProvider);
  }

  void _onDeviceEvent(DeviceEventEvent event) {
    final severity = event.payload['severity']?.toString();
    if (severity != 'warning' && severity != 'critical') return;
    ref.invalidate(badgesProvider);
    final category = event.payload['category']?.toString() ?? 'device';
    final muted = ref.read(mutedCategoriesProvider).valueOrNull ?? const <String>{};
    if (category != 'safety' && muted.contains(category)) return;

    final devices = ref.read(devicesProvider).valueOrNull ?? const [];
    final deviceName = devices.where((d) => d.mac == event.mac).map((d) => d.name).firstOrNull ?? 'Thiết bị';
    final data = event.payload['data'] is Map
        ? Map<String, dynamic>.from(event.payload['data'] as Map)
        : <String, dynamic>{};
    final eventName = event.payload['event_name']?.toString() ?? '';
    final title = NotificationLabels.eventTitle(eventName, data);
    if (SafetyAlarm.raises(category: category, severity: severity)) {
      _raiseAlarm(SafetyAlarm(
        mac: event.mac,
        deviceName: deviceName,
        title: title,
        at: DateTime.tryParse(event.timestamp) ?? DateTime.now(),
        icon: SafetyAlarm.iconFor(eventName, data),
      ));
      return;
    }
    _show('$deviceName: $title', route: AppRoutes.profileNotifications, critical: severity == 'critical');
  }

  /// Fire, gas or smoke while the app is open: a full screen the user answers,
  /// not a strip that disappears. Alarms that come while it is open join it.
  Future<void> _raiseAlarm(SafetyAlarm alarm) async {
    // Alarms already answered are not listed again.
    final onScreen = _alarmShown ? _alarms.value : const <SafetyAlarm>[];
    _alarms.value = [alarm, for (final shown in onScreen) if (!shown.sameAs(alarm)) shown];
    if (_alarmShown) return;
    _alarmShown = true;
    final device = await showSafetyAlarm(context, _alarms);
    if (!mounted) return;
    _alarmShown = false;
    if (device != null) context.push('/device/$device');
  }

  void _show(String message, {String? route, bool critical = false, String actionLabel = 'Xem'}) {
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message, style: critical ? TextStyle(color: scheme.onError) : null),
      backgroundColor: critical ? scheme.error : null,
      duration: Duration(seconds: critical ? 10 : 4),
      action: route == null
          ? null
          : SnackBarAction(
              label: actionLabel,
              textColor: critical ? scheme.onError : null,
              onPressed: () => context.push(route),
            ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    // Keep the muted categories loaded so live alerts can respect them.
    ref.watch(mutedCategoriesProvider);
    return widget.child;
  }
}
