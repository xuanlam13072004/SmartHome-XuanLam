import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/core/network/websocket_client.dart';
import 'package:smarthome_app/features/auth/providers/auth_provider.dart';
import 'package:smarthome_app/features/auth/repositories/auth_repository.dart';
import 'package:smarthome_app/features/dashboard/providers/realtime_provider.dart';
import 'package:smarthome_app/features/push/push_notifications.dart';

/// A server that never answers "sign out".
class _SilentServer implements IAuthRepository {
  bool cleared = false;

  @override
  Future<void> logout() => Completer<void>().future;

  @override
  Future<void> clearLocalSession() async {
    cleared = true;
  }

  @override
  Future<String?> getValidToken() async => 'token';

  @override
  Future<bool> hasSession() async => !cleared;

  @override
  Future<String?> getToken() async => 'token';

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<void> register(String email, String password, String fullName) async {}

  @override
  Future<String> reauthenticate(String password) async => 'reauth';

  @override
  Future<void> expireSession() async {}
}

/// Firebase never answers when this phone's push token is dropped.
class _StuckPush extends PushNotifications {
  _StuckPush(super.ref);

  @override
  Future<void> stop({required bool signedIn}) => Completer<void>().future;
}

/// Dropping the push token fails.
class _BrokenPush extends PushNotifications {
  _BrokenPush(super.ref);

  @override
  Future<void> stop({required bool signedIn}) async => throw StateError('Firebase is not ready');
}

ProviderContainer _app(_SilentServer server, PushNotifications Function(Ref ref) push) {
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(server),
      pushNotificationsProvider.overrideWith(push),
      webSocketClientProvider.overrideWithValue(
        WebSocketClient(url: 'ws://localhost:1/ws', authRepository: server),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUp(() => AuthController.stepLimit = const Duration(milliseconds: 50));
  tearDown(() => AuthController.stepLimit = const Duration(seconds: 4));

  test('"Đăng xuất" signs the phone out even when Firebase and the server never answer', () async {
    final server = _SilentServer();
    final app = _app(server, _StuckPush.new);
    await app.read(authControllerProvider.notifier).login('a@b.vn', 'secret');
    expect(app.read(authControllerProvider), AuthState.authenticated);

    await app.read(authControllerProvider.notifier).logout();
    expect(app.read(authControllerProvider), AuthState.unauthenticated);
    expect(server.cleared, isTrue, reason: 'no token of the session stays on the phone');
  });

  test('"Đăng xuất" signs the phone out when dropping the push token fails', () async {
    final server = _SilentServer();
    final app = _app(server, _BrokenPush.new);
    await app.read(authControllerProvider.notifier).login('a@b.vn', 'secret');

    await app.read(authControllerProvider.notifier).logout();
    expect(app.read(authControllerProvider), AuthState.unauthenticated);
    expect(server.cleared, isTrue);
  });
}
