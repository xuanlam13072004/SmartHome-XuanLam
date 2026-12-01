import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/main.dart';
import 'package:smarthome_app/features/auth/providers/auth_provider.dart';
import 'package:smarthome_app/features/auth/repositories/auth_repository.dart';
import 'package:smarthome_app/data/datasources/remote/device_remote_data_source.dart';
import 'package:smarthome_app/data/models/dto/device_dto.dart';
import 'package:smarthome_app/data/models/dto/product_dto.dart';

class _AuthenticatedAuthRepository implements IAuthRepository {
  @override
  Future<String?> getValidToken() async => 'widget-test-token';

  @override
  Future<bool> hasSession() async => true;

  @override
  Future<String?> getToken() async => 'widget-test-token';

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<void> logout() async {}

  @override
  Future<void> register(
    String email,
    String password,
    String fullName,
  ) async {}

  @override
  Future<String> reauthenticate(String password) async => 'reauth-token';

  @override
  Future<void> expireSession() async {}

  @override
  Future<void> clearLocalSession() async {}
}

class _EmptyDeviceRemoteDataSource implements IDeviceRemoteDataSource {
  DeviceDto _device(String mac, {String name = 'Test Device'}) => DeviceDto(
        mac: mac,
        ownerId: 'test-owner',
        name: name,
        productId: 'test-product',
        catalogRevision: 1,
        isActive: true,
        isOnline: false,
        stateVersion: 0,
        instances: const {},
        diagnostics: const {},
        permissions: const [],
      );

  @override
  Future<DeviceDto> claimDevice(String mac, String secretKey,
      {String? name}) async {
    return _device(mac, name: name ?? 'Test Device');
  }

  @override
  Future<List<DeviceDto>> getDevices() async => [];

  @override
  Future<List<ProductDto>> getProducts() async => [];

  @override
  Future<Map<String, dynamic>> createOperation(
    String mac,
    String instance,
    String operationName,
    Map<String, dynamic> input, {
    int? expectedStateVersion,
    String? idempotencyKey,
    String? reauthToken,
    String? devicePin,
  }) async => {'success': true};

  @override
  Future<Map<String, dynamic>> getOperation(String mac, String operationId) async =>
      {'status': 'succeeded'};

  @override
  Future<Map<String, dynamic>> createResourceSession(
    String mac,
    String instanceId,
    String resourceId, {
    String? reauthToken,
  }) async => {'status': 'ready'};

  @override
  Future<Map<String, dynamic>> replaceCredential(
    String mac,
    String instanceId,
    String credentialName,
    String material, {
    String? label,
    String? reauthToken,
  }) async => {'status': 'queued'};

  @override
  Future<void> unpairDevice(String mac) async {}

  @override
  Future<void> setDeviceRoom(String mac, String? roomId) async {}

  @override
  Future<DeviceDto> updateDeviceName(String mac, String name) async {
    return _device(mac, name: name);
  }
}

void main() {
  testWidgets('App Shell and Navigation renders without error',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            _AuthenticatedAuthRepository(),
          ),
          deviceRemoteDataSourceProvider.overrideWithValue(
            _EmptyDeviceRemoteDataSource(),
          ),
        ],
        child: const SmartHomeApp(),
      ),
    );
    // Splash intentionally contains a continuously animating progress indicator,
    // so pump deterministic durations instead of pumpAndSettle().
    await tester.pump(const Duration(milliseconds: 801));
    await tester.pump(const Duration(milliseconds: 300));

    // Đảm bảo Tổng quan hiện lên đầu tiên (tiêu đề "Thiết bị" luôn có, kể cả
    // khi danh sách thiết bị còn đang tải).
    expect(find.text('Thiết bị'), findsOneWidget);

    // Đảm bảo có thanh menu (NeuBottomBar): 4 tab và nút Trợ lý ở giữa
    expect(find.text('Tổng quan'), findsOneWidget);
    expect(find.text('Phòng'), findsOneWidget);
    expect(find.text('Trợ lý'), findsOneWidget);
    expect(find.text('Kịch bản'), findsOneWidget);
    expect(find.text('Cá nhân'), findsOneWidget);
  });
}
