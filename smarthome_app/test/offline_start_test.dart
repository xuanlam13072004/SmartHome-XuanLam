import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/core/storage/token_storage.dart';
import 'package:smarthome_app/core/utils/app_error_mapper.dart';
import 'package:smarthome_app/data/datasources/remote/auth_remote_data_source.dart';
import 'package:smarthome_app/data/datasources/remote/device_remote_data_source.dart';
import 'package:smarthome_app/data/models/dto/device_dto.dart';
import 'package:smarthome_app/data/models/dto/product_dto.dart';
import 'package:smarthome_app/features/auth/providers/auth_provider.dart';
import 'package:smarthome_app/features/auth/repositories/auth_repository.dart';
import 'package:smarthome_app/main.dart';

/// Tokens kept in memory instead of the phone's secure storage.
class _Tokens implements ITokenStorage {
  String? access;
  String? refresh;
  String? session;

  @override
  Future<void> saveTokens({required String accessToken, required String refreshToken, required String sessionId}) async {
    access = accessToken;
    refresh = refreshToken;
    session = sessionId;
  }

  @override
  Future<String?> getAccessToken() async => access;

  @override
  Future<void> saveAccessToken(String accessToken) async {
    access = accessToken;
  }

  @override
  Future<String?> getRefreshToken() async => refresh;

  @override
  Future<String?> getSessionId() async => session;

  @override
  Future<void> clearTokens() async {
    access = null;
    refresh = null;
    session = null;
  }

  @override
  Future<void> saveUserId(String userId) async {}

  @override
  Future<String?> getUserId() async => null;
}

/// The sign-in server: /auth/refresh answers with [refreshed].
class _AuthServer implements IAuthRemoteDataSource {
  _AuthServer(this.refreshed);

  final Future<Map<String, dynamic>> Function() refreshed;
  int refreshes = 0;

  @override
  Future<Map<String, dynamic>> refresh(String sessionId, String refreshToken) {
    refreshes++;
    return refreshed();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An access token (JWT) that expires at [at].
String _token(DateTime at) {
  String part(Map<String, Object> json) => base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'exp': at.millisecondsSinceEpoch ~/ 1000})}.signature';
}

DioException _offline() =>
    DioException(requestOptions: RequestOptions(path: '/auth/refresh'), type: DioExceptionType.connectionError);

DioException _refused(int status, String code, [String message = 'Something went wrong']) => DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.badResponse,
      response: Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(path: '/x'),
        statusCode: status,
        data: {
          'error': {'code': code, 'message': message},
        },
      ),
    );

/// Opening the app with a session whose access token expired 20 minutes ago.
Future<(AuthState, _Tokens, _AuthServer)> _open(Future<Map<String, dynamic>> Function() refreshed) async {
  final tokens = _Tokens()
    ..access = _token(DateTime.now().subtract(const Duration(minutes: 20)))
    ..refresh = 'refresh'
    ..session = 'session';
  final server = _AuthServer(refreshed);
  final app = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(ApiAuthRepository(remoteDataSource: server, tokenStorage: tokens)),
    ],
  );
  addTearDown(app.dispose);
  await app.read(authControllerProvider.notifier).checkAuth();
  return (app.read(authControllerProvider), tokens, server);
}

/// Signed in, while the server cannot be reached.
class _KeptSession implements IAuthRepository {
  @override
  Future<String?> getValidToken() async => null;

  @override
  Future<bool> hasSession() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Devices that cannot be loaded until [reachable].
class _Devices implements IDeviceRemoteDataSource {
  bool reachable = false;
  int loads = 0;

  @override
  Future<List<DeviceDto>> getDevices() async {
    loads++;
    if (!reachable) throw _offline();
    return [];
  }

  @override
  Future<List<ProductDto>> getProducts() async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Opening the app', () {
    test('offline or with the server off, the user stays signed in and the session is kept', () async {
      final (state, tokens, server) = await _open(() => Future.error(_offline()));
      expect(state, AuthState.authenticated);
      expect(server.refreshes, 1);
      expect((tokens.refresh, tokens.session), ('refresh', 'session'));
    });

    test('a session the server ended leads to sign-in', () async {
      final (state, tokens, _) = await _open(() => Future.error(_refused(401, 'INVALID_REFRESH_TOKEN')));
      expect(state, AuthState.unauthenticated);
      expect(tokens.refresh, isNull);
    });

    test('a session renewed on opening', () async {
      final fresh = _token(DateTime.now().add(const Duration(minutes: 15)));
      final (state, tokens, _) =
          await _open(() async => {'access_token': fresh, 'refresh_token': 'refresh-2', 'session_id': 'session'});
      expect(state, AuthState.authenticated);
      expect((tokens.access, tokens.refresh), (fresh, 'refresh-2'));
    });

    test('nobody signed in on this phone', () async {
      final server = _AuthServer(() => Future.error(_offline()));
      final app = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(ApiAuthRepository(remoteDataSource: server, tokenStorage: _Tokens())),
        ],
      );
      addTearDown(app.dispose);
      await app.read(authControllerProvider.notifier).checkAuth();
      expect(app.read(authControllerProvider), AuthState.unauthenticated);
      expect(server.refreshes, 0);
    });

    testWidgets('offline: the home opens, says why the devices are missing and loads them on "Thử lại"',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 1200);
      addTearDown(tester.view.reset);
      final devices = _Devices();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_KeptSession()),
            deviceRemoteDataSourceProvider.overrideWithValue(devices),
          ],
          child: const SmartHomeApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Chào mừng trở lại'), findsNothing, reason: 'not sent to sign-in');
      expect(find.text('Chưa tải được danh sách thiết bị'), findsOneWidget);
      expect(find.text('Không thể kết nối tới máy chủ'), findsOneWidget);

      devices.reachable = true;
      await tester.ensureVisible(find.text('Thử lại'));
      await tester.pump();
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(devices.loads, greaterThanOrEqualTo(2));
      expect(find.text('Chưa tải được danh sách thiết bị'), findsNothing);
      expect(find.text('Chưa có thiết bị nào'), findsOneWidget);
    });
  });

  group('Errors in Vietnamese', () {
    test('known codes, including sharing ones that showed "Lỗi: CODE" before', () {
      expect(AppErrorMapper.mapError(_refused(409, 'ALREADY_MEMBER', 'This person already has access')),
          'Người này đã có quyền dùng thiết bị');
      expect(AppErrorMapper.mapError(_refused(400, 'CANNOT_INVITE_SELF')),
          'Bạn là chủ thiết bị này nên không cần tự mời mình');
      expect(AppErrorMapper.mapError(_refused(409, 'INVITE_EXPIRED')), 'Lời mời đã hết hạn. Hãy nhờ chủ thiết bị mời lại');
    });

    test("a code the app does not know: the server's Vietnamese, else the status, never the code", () {
      expect(
        AppErrorMapper.mapError(
            _refused(409, 'PUSH_NO_DEVICE', 'Chưa gửi được: điện thoại này chưa đăng ký nhận thông báo.')),
        'Chưa gửi được: điện thoại này chưa đăng ký nhận thông báo.',
      );
      expect(AppErrorMapper.mapError(_refused(500, 'SOMETHING_NEW', 'Database exploded')), 'Lỗi máy chủ. Vui lòng thử lại sau');
      expect(AppErrorMapper.mapError(_refused(418, 'SOMETHING_NEW')), AppErrorMapper.generic);
      expect(AppErrorMapper.messageForCode('SOMETHING_NEW'), AppErrorMapper.genericReason);
    });

    test('an exception shows only Vietnamese written for the user', () {
      expect(AppErrorMapper.mapError(const FormatException('QR payload must be a JSON object')), AppErrorMapper.generic);
      expect(AppErrorMapper.mapError(Exception('Invalid login response')), AppErrorMapper.generic);
      expect(AppErrorMapper.mapError(Exception('Không đọc được mã QR')), 'Không đọc được mã QR');
      expect(AppErrorMapper.mapError(StateError('boom')), AppErrorMapper.generic);
    });

    test('no jargon left in the known messages', () {
      for (final code in [
        'INVALID_REFRESH_TOKEN',
        'TOKEN_INVALID',
        'INVALID_DEVICE_PRODUCT_REVISION',
        'PRODUCT_REVISION_UNAVAILABLE',
        'RESOURCE_SESSION_REQUIRED',
        'RESOURCE_SESSION_NOT_FOUND',
        'MEDIA_RELAY_NOT_CONFIGURED',
      ]) {
        final message = AppErrorMapper.messageForCode(code);
        expect(message, isNot(matches(RegExp('token|Token|Product|tài nguyên|cấu hình'))), reason: code);
        expect(message, isNot(AppErrorMapper.genericReason), reason: code);
      }
    });
  });
}
