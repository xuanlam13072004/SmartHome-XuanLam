import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/core/core.dart';
import 'package:smarthome_app/features/notifications/presentation/notification_settings_screen.dart';
import 'package:smarthome_app/features/notifications/providers/notification_providers.dart';
import 'package:smarthome_app/features/push/push_notifications.dart';

/// Push notifications in a given state; never talks to Firebase.
class _Push extends PushNotifications {
  _Push(super.ref, this._state, {bool server = true}) : _server = server;

  final PushStatus _state;
  final bool _server;

  @override
  PushStatus get status => _state;

  @override
  bool get serverReady => _server;

  @override
  Future<void> start() async {}
}

Future<void> _open(WidgetTester tester, PushStatus status, {bool server = true}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        mutedCategoriesProvider.overrideWith((ref) async => <String>{}),
        pushNotificationsProvider.overrideWith((ref) => _Push(ref, status, server: server)),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const NotificationSettingsScreen()),
    ),
  );
  await tester.pump();
}

const _short = 'Chọn loại cảnh báo muốn nhận trong ứng dụng và trong trang Thông báo.';

void main() {
  for (final (status, server) in [
    (PushStatus.notConfigured, true),
    (PushStatus.unsupported, true),
    (PushStatus.idle, true),
    (PushStatus.enabled, false),
  ]) {
    testWidgets('nothing about push when it cannot reach the phone (${status.name}, server $server)', (tester) async {
      await _open(tester, status, server: server);
      expect(find.textContaining('Firebase'), findsNothing);
      expect(find.textContaining('thông báo đẩy'), findsNothing);
      expect(find.text('Gửi thông báo thử'), findsNothing);
      expect(find.text(_short), findsOneWidget);
      expect(find.text('An toàn cháy nổ'), findsOneWidget);
    });
  }

  testWidgets('push that works is shown with a test', (tester) async {
    await _open(tester, PushStatus.enabled);
    expect(find.text('Thông báo đẩy đang bật'), findsOneWidget);
    expect(find.text('Gửi thông báo thử'), findsOneWidget);
    expect(find.textContaining('qua thông báo đẩy khi ứng dụng đang tắt'), findsOneWidget);
  });

  testWidgets('push the user turned off says where to turn it back on', (tester) async {
    await _open(tester, PushStatus.denied);
    expect(find.text('Thông báo đang bị tắt'), findsOneWidget);
    expect(find.text('Bật lại trong Cài đặt của điện thoại → Ứng dụng → Ace → Thông báo.'), findsOneWidget);
    expect(find.text('Gửi thông báo thử'), findsNothing);
    expect(find.text(_short), findsOneWidget);
  });
}
