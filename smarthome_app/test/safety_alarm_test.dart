import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:smarthome_app/core/network/websocket_client.dart';
import 'package:smarthome_app/core/widgets/widgets.dart';
import 'package:smarthome_app/domain/models/device_model.dart';
import 'package:smarthome_app/domain/models/ws_events.dart';
import 'package:smarthome_app/features/dashboard/providers/devices_provider.dart';
import 'package:smarthome_app/features/dashboard/providers/realtime_provider.dart';
import 'package:smarthome_app/features/dashboard/repositories/realtime_repository.dart';
import 'package:smarthome_app/features/notifications/providers/notification_providers.dart';
import 'package:smarthome_app/features/notifications/widgets/safety_alarm.dart';
import 'package:smarthome_app/features/profile/widgets/account_event_listener.dart';
import 'package:smarthome_app/features/push/push_notifications.dart';

const _kitchen = 'AA:00:00:00:00:10';
const _living = 'AA:00:00:00:00:11';
const _roof = 'AA:00:00:00:00:12';
const _door = 'AA:00:00:00:00:13';

DeviceModel _device(String mac, String name) => DeviceModel(
      mac: mac,
      ownerId: 'owner',
      name: name,
      productId: 'product',
      icon: Icons.sensors,
      status: DeviceStatus.online,
      rawState: const {},
      diagnostics: const {},
      capabilities: const [],
    );

class _Home extends Devices {
  @override
  Future<List<DeviceModel>> build() async => [
        _device(_kitchen, 'Cảm biến bếp'),
        _device(_living, 'Cảm biến phòng khách'),
        _device(_roof, 'Mái che'),
        _device(_door, 'Cửa chính'),
      ];
}

class _Realtime implements IRealtimeRepository {
  final _events = StreamController<WsEvent>.broadcast(sync: true);

  void emit(WsEvent event) => _events.add(event);

  @override
  Stream<WsEvent> get eventStream => _events.stream;

  @override
  Stream<ConnectionStatus> get statusStream => const Stream.empty();

  @override
  void connect() {}

  @override
  void disconnect() {}
}

class _NoPush extends PushNotifications {
  _NoPush(super.ref);

  @override
  Future<void> start() async {}
}

DeviceEventEvent _event(String mac, String name, String severity, String category,
        [Map<String, dynamic> data = const {}]) =>
    DeviceEventEvent(
      mac: mac,
      payload: {'event_name': name, 'severity': severity, 'category': category, 'data': data},
      timestamp: '2026-12-01T07:42:00Z',
    );

Future<_Realtime> _openApp(WidgetTester tester) async {
  final realtime = _Realtime();
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, __) => Scaffold(
        body: AccountEventListener(
          child: Consumer(builder: (context, ref, _) {
            ref.watch(devicesProvider);
            return const Center(child: Text('Trang chính'));
          }),
        ),
      ),
    ),
    GoRoute(
      path: '/device/:mac',
      builder: (_, state) => Scaffold(body: Text('Trang thiết bị ${state.pathParameters['mac']}')),
    ),
    GoRoute(path: '/profile/notifications', builder: (_, __) => const Scaffold(body: Text('Thông báo'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      realtimeRepositoryProvider.overrideWithValue(realtime),
      devicesProvider.overrideWith(_Home.new),
      mutedCategoriesProvider.overrideWith((ref) async => <String>{}),
      pushNotificationsProvider.overrideWith(_NoPush.new),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pump();
  return realtime;
}

Future<void> _wait(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('Fire, gas, smoke while the app is open (item 10)', () {
    testWidgets('a full-screen alarm names the device; "Xem thiết bị" opens it', (tester) async {
      final realtime = await _openApp(tester);

      realtime.emit(_event(_kitchen, 'incident_started', 'critical', 'safety', {'cause': 'gas'}));
      await _wait(tester);

      expect(find.byType(SafetyAlarmView), findsOneWidget);
      expect(find.text('Báo động: rò rỉ khí gas'), findsOneWidget);
      expect(find.textContaining('Cảm biến bếp · lúc '), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing, reason: 'the alarm replaces the strip');

      await tester.tap(find.text('Xem thiết bị'));
      await _wait(tester);
      expect(find.byType(SafetyAlarmView), findsNothing);
      expect(find.text('Trang thiết bị $_kitchen'), findsOneWidget);
    });

    testWidgets('alarms that come while it is open join it; "Tôi đã biết" closes it', (tester) async {
      final realtime = await _openApp(tester);

      realtime.emit(_event(_kitchen, 'gas_threshold_crossed', 'critical', 'safety'));
      await _wait(tester);
      realtime.emit(_event(_living, 'flame_detected', 'critical', 'safety'));
      await _wait(tester);

      expect(find.byType(SafetyAlarmView), findsOneWidget, reason: 'one screen, not two');
      expect(find.text('Phát hiện lửa'), findsOneWidget, reason: 'the newest on top');
      expect(find.text('Cảm biến phòng khách · lúc ${_clock()}'), findsOneWidget);
      expect(find.text('Cũng vừa báo'), findsOneWidget);
      expect(find.textContaining('Cảm biến bếp: Khí gas vượt ngưỡng'), findsOneWidget);

      await tester.tap(find.text('Tôi đã biết'));
      await _wait(tester);
      expect(find.byType(SafetyAlarmView), findsNothing);
      expect(find.text('Trang chính'), findsOneWidget);

      realtime.emit(_event(_kitchen, 'smoke_threshold_crossed', 'critical', 'safety'));
      await _wait(tester);
      expect(find.text('Khói vượt ngưỡng'), findsOneWidget, reason: 'a new alarm opens the screen again');
      expect(find.text('Cũng vừa báo'), findsNothing, reason: 'answered alarms are not listed again');
    });

    testWidgets('ordinary warnings and door alerts stay a strip at the bottom', (tester) async {
      final realtime = await _openApp(tester);

      realtime.emit(_event(_roof, 'rain_started', 'warning', 'outdoor'));
      await _wait(tester);
      expect(find.byType(SafetyAlarmView), findsNothing);
      expect(find.text('Mái che: Trời bắt đầu mưa'), findsOneWidget);

      ScaffoldMessenger.of(tester.element(find.text('Trang chính'))).removeCurrentSnackBar();
      await _wait(tester);
      realtime.emit(_event(_door, 'pin_locked_out', 'critical', 'security'));
      await _wait(tester);
      expect(find.byType(SafetyAlarmView), findsNothing);
      expect(find.text('Cửa chính: Bàn phím tạm khóa do nhập sai nhiều lần'), findsOneWidget);
    });
  });
}

/// The time of the test events (07:42 UTC) on this computer's clock.
String _clock() {
  final t = DateTime.parse('2026-12-01T07:42:00Z').toLocal();
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
