import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../../core/network/session_events.dart';
import '../../../core/storage/token_storage_provider.dart';
import '../../../data/datasources/remote/auth_remote_data_source_provider.dart';
import '../repositories/auth_repository.dart';
import '../../dashboard/providers/realtime_provider.dart';
import '../../dashboard/providers/devices_provider.dart';
import '../../push/push_notifications.dart';

part 'auth_provider.g.dart';

enum AuthState {
  unknown,
  checking,
  authenticated,
  unauthenticated,
  refreshing,
  expired,
}

@Riverpod(keepAlive: true)
IAuthRepository authRepository(Ref ref) {
  final remoteDataSource = ref.watch(authRemoteDataSourceProvider);
  final tokenStorage = ref.watch(tokenStorageProvider);
  return ApiAuthRepository(
    remoteDataSource: remoteDataSource,
    tokenStorage: tokenStorage,
  );
}

@Riverpod(keepAlive: true)
class AuthController extends _$AuthController {
  @override
  AuthState build() {
    final subscription = SessionEvents.expired.listen((_) => _onSessionExpired());
    ref.onDispose(subscription.cancel);
    return AuthState.unknown;
  }

  /// The server ended this session (signed out elsewhere, password changed,
  /// account deleted): drop live data and go back to sign-in.
  void _onSessionExpired() {
    if (state != AuthState.authenticated) return;
    _resetSessionState();
    state = AuthState.expired;
  }

  /// Ends the session on this device only, for when the server-side session
  /// is already gone (for example after deleting the account).
  Future<void> signOutLocally() async {
    await ref.read(authRepositoryProvider).clearLocalSession();
    _resetSessionState();
    state = AuthState.unauthenticated;
  }

  void _resetSessionState() {
    ref.read(webSocketClientProvider).disconnect();
    ref.invalidate(devicesProvider);
    ref.invalidate(realtimeRepositoryProvider);
  }

  /// Opening the app: signed in when a session is kept, even when the server
  /// cannot be reached right now (no network, the home server off). The app
  /// then shows "Mất kết nối" and loads once the connection is back; only a
  /// session the server ended leads to sign-in. Before, opening the app
  /// offline more than 15 minutes after its last use (the access token had
  /// expired) went to sign-in although nothing had signed the user out.
  Future<void> checkAuth() async {
    state = AuthState.checking;
    final repository = ref.read(authRepositoryProvider);
    // Renews the access token when it has expired; a session the server ended
    // is forgotten on the way (no session is kept after that).
    final token = await repository.getValidToken();
    state = token != null || await repository.hasSession()
        ? AuthState.authenticated
        : AuthState.unauthenticated;
  }

  Future<void> login(String email, String password) async {
    try {
      await ref.read(authRepositoryProvider).login(email, password);
      state = AuthState.authenticated;
    } catch (e) {
      state = AuthState.unauthenticated;
      rethrow;
    }
  }

  Future<void> register(String email, String password, String fullName) async {
    await ref.read(authRepositoryProvider).register(email, password, fullName);
  }

  /// How long signing out waits for each step that talks to Firebase or
  /// the server.
  @visibleForTesting
  static Duration stepLimit = const Duration(seconds: 4);

  /// Signs this phone out. It is signed out whatever happens: telling the
  /// server (forgetting this phone's push token, ending the session) is tried
  /// for a few seconds each and never stops it. Before, an unanswered
  /// Firebase call kept the "Đăng xuất" button from doing anything.
  Future<void> logout() async {
    final repository = ref.read(authRepositoryProvider);
    // While the session still works: this phone stops receiving the account's pushes.
    await _tryBriefly(() => ref.read(pushNotificationsProvider).stop(signedIn: true));
    await _tryBriefly(repository.logout);
    // Whatever the server answered, no token of the session stays on the phone.
    await _tryBriefly(repository.clearLocalSession);
    try {
      _resetSessionState();
    } catch (_) {
      // Live data is set up again at the next sign-in.
    }
    state = AuthState.unauthenticated;
  }

  static Future<void> _tryBriefly(Future<void> Function() step) async {
    try {
      await step().timeout(stepLimit);
    } catch (_) {
      // Offline, failing or too slow: signing out on this phone goes on.
    }
  }
}
