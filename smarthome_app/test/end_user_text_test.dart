import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:smarthome_app/core/platform/client_info.dart';
import 'package:smarthome_app/core/core.dart';
import 'package:smarthome_app/core/widgets/widgets.dart';
import 'package:smarthome_app/domain/models/device_model.dart';
import 'package:smarthome_app/domain/models/device_topology.dart';
import 'package:smarthome_app/features/dashboard/presentation/add_device_sheet.dart';
import 'package:smarthome_app/features/dashboard/presentation/device_detail_screen.dart';
import 'package:smarthome_app/features/dashboard/presentation/qr_scanner_screen.dart';
import 'package:smarthome_app/features/dashboard/providers/devices_provider.dart';
import 'package:smarthome_app/features/dashboard/widgets/device_topology_panel.dart';
import 'package:smarthome_app/features/rooms/data/room_models.dart';
import 'package:smarthome_app/features/rooms/providers/rooms_providers.dart';

const _hint = 'Hướng camera vào mã QR\ntrên thiết bị để kết nối';

/// Shown on a 320 × 568 phone (the smallest the app supports).
void _smallPhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 568);
  addTearDown(tester.view.reset);
}

/// The scan screen with a camera that never starts (no camera in tests).
Future<MobileScannerController> _openScanner(WidgetTester tester) async {
  final camera = MobileScannerController(autoStart: false);
  await tester.pumpWidget(ProviderScope(
    overrides: [roomsProvider.overrideWith(_NoRooms.new)],
    child: MaterialApp(theme: AppTheme.light, home: QRScannerScreen(controller: camera)),
  ));
  await tester.pump();
  return camera;
}

class _NoRooms extends RoomsController {
  @override
  Future<RoomList> build() async => const RoomList(rooms: [], maxRooms: 10);
}

void _cameraFails(MobileScannerController camera, MobileScannerErrorCode code) {
  camera.value = camera.value.copyWith(isInitialized: true, error: MobileScannerException(errorCode: code));
}

const _jargon = ['Simulator', 'smarthome-device', 'Ctrl+V', 'MAC Address', 'Secret Key', 'permission'];

void _noJargon() {
  for (final word in _jargon) {
    expect(find.textContaining(word), findsNothing, reason: word);
  }
}

DeviceModel _device(String mac, String name, DeviceTopology topology) => DeviceModel(
      mac: mac,
      ownerId: 'owner',
      name: name,
      productId: 'product',
      icon: Icons.sensors,
      status: DeviceStatus.online,
      rawState: const {},
      diagnostics: const {},
      capabilities: const [],
      topology: topology,
    );

const _door = 'AA:00:00:00:00:01';
const _hubTopology = DeviceTopology(
  networkId: 'network-home-1',
  role: DeviceTopologyRole.hub,
  epoch: 12,
  state: DeviceTopologyState.stable,
  transportMode: DeviceTransportMode.hub,
  joinRank: 1,
  activeHubMac: _door,
);
const _nodeTopology = DeviceTopology(
  networkId: 'network-home-1',
  role: DeviceTopologyRole.node,
  epoch: 12,
  state: DeviceTopologyState.stable,
  transportMode: DeviceTransportMode.relay,
  joinRank: 2,
  activeHubMac: _door,
);

/// The device list: fails (offline) until [reachable].
class _Devices extends Devices {
  static bool reachable = false;
  static int loads = 0;

  @override
  Future<List<DeviceModel>> build() async {
    loads++;
    if (!reachable) throw Exception('offline');
    return [_device(_door, 'Cửa chính', _hubTopology)];
  }
}

class _NeverLoads extends Devices {
  @override
  Future<List<DeviceModel>> build() => Completer<List<DeviceModel>>().future;
}

Future<GoRouter> _openDevicePage(WidgetTester tester, Devices Function() devices, {bool direct = false}) async {
  final router = GoRouter(
    initialLocation: direct ? '/device/$_door' : '/dashboard',
    routes: [
      GoRoute(path: '/dashboard', builder: (_, __) => const Scaffold(body: Text('Tổng quan'))),
      GoRoute(path: '/device/:mac', builder: (_, state) => DeviceDetailScreen(deviceMac: state.pathParameters['mac']!)),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [devicesProvider.overrideWith(devices)],
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  ));
  if (!direct) {
    unawaited(router.push('/device/$_door'));
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return router;
}

void main() {
  group('Scanning a QR code (items 12, 13, 21)', () {
    testWidgets('at 320 px the hint sits above the frame and the buttons below, apart', (tester) async {
      _smallPhone(tester);
      await _openScanner(tester);

      final hint = tester.getRect(find.text(_hint));
      const frameTop = (568 - 320 * 0.7) / 2;
      expect(hint.bottom, lessThanOrEqualTo(frameTop), reason: 'not over the frame');
      for (final button in ['Nhập mã thủ công', 'Dán mã ghép nối']) {
        final rect = tester.getRect(find.text(button));
        expect(rect.overlaps(hint), isFalse, reason: button);
        expect(rect.top, greaterThan(568 - frameTop), reason: '$button below the frame');
        expect(rect.bottom, lessThanOrEqualTo(568));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('camera not allowed: says so in Vietnamese and offers Thử lại', (tester) async {
      _smallPhone(tester);
      final camera = await _openScanner(tester);

      _cameraFails(camera, MobileScannerErrorCode.permissionDenied);
      await tester.pump();

      expect(find.text('Ace chưa được dùng camera'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text(_hint), findsNothing);
      expect(find.text('Nhập mã thủ công'), findsOneWidget, reason: 'the other ways stay');
      _noJargon();
      expect(tester.takeException(), isNull);
    });

    testWidgets('no camera at all: no Thử lại, only the other ways', (tester) async {
      final camera = await _openScanner(tester);

      _cameraFails(camera, MobileScannerErrorCode.unsupported);
      await tester.pump();

      expect(find.text('Máy này không có camera để quét'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
    });

    testWidgets('pasting a pairing code speaks of the label, not of the Simulator or JSON', (tester) async {
      await _openScanner(tester);

      await tester.tap(find.text('Dán mã ghép nối'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Mã ghép nối là nội dung của tem QR'), findsOneWidget);
      expect(find.text('Dán mã ghép nối vào đây'), findsOneWidget);
      _noJargon();

      await tester.enterText(find.byType(TextField), 'abc');
      await tester.tap(find.text('Tiếp tục'));
      await tester.pump();
      expect(find.text('Đây không phải mã ghép nối của thiết bị. Hãy sao chép lại mã trên tem.'), findsOneWidget);
    });
  });

  group('Adding a device by hand (item 14)', () {
    testWidgets('plain labels, plain errors, a name of at most 120 letters', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [roomsProvider.overrideWith(_NoRooms.new)],
        child: MaterialApp(theme: AppTheme.light, home: const Scaffold(body: AddDeviceSheet())),
      ));
      await tester.pump();

      expect(find.text('Mã thiết bị'), findsOneWidget);
      expect(find.text('Mã bảo mật'), findsOneWidget);
      _noJargon();

      await tester.tap(find.text('Kết nối'));
      await tester.pump();
      expect(find.text('Hãy nhập mã thiết bị và mã bảo mật in trên tem'), findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(2), 'Đ' * 130);
      expect(tester.widget<TextField>(fields.at(2)).controller!.text.length, DeviceClaimRules.nameMax);
    });

    test('the rules match what the server accepts', () {
      expect(DeviceClaimRules.problem(code: 'AA:BB:CC:DD:EE:FF', secret: 'secret-12'), isNull);
      expect(DeviceClaimRules.problem(code: 'AA-BB-CC', secret: 'secret-12'), startsWith('Mã thiết bị chưa đúng'));
      expect(DeviceClaimRules.problem(code: 'AA:BB:CC:DD:EE:FF', secret: 'short'), startsWith('Mã bảo mật chưa đúng'));
      expect(DeviceClaimRules.problem(code: '', secret: ''), 'Hãy nhập mã thiết bị và mã bảo mật in trên tem');
    });
  });

  group('Network panel in plain words (item 17)', () {
    test('central device, through a named device, or directly', () {
      expect(DeviceTopologyPanel.explain(_hubTopology, null).$1, 'Đang là thiết bị trung tâm');
      expect(DeviceTopologyPanel.explain(_nodeTopology, 'Cửa chính').$1, 'Kết nối qua Cửa chính');
      expect(DeviceTopologyPanel.explain(_nodeTopology, null).$1, 'Kết nối qua thiết bị trung tâm');
      expect(
        DeviceTopologyPanel.explain(_nodeTopology.copyWith(transportMode: DeviceTransportMode.directFallback), null).$1,
        'Đang kết nối thẳng tới máy chủ',
      );
    });

    testWidgets('names the central device and shows no codes, ranks or network ids', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: DeviceNames(
            byMac: {_door: 'Cửa chính'},
            child: DeviceTopologyPanel(topology: _nodeTopology),
          ),
        ),
      ));

      expect(find.text('Kết nối qua Cửa chính'), findsOneWidget);
      for (final jargon in ['Hub', 'Node', '#', 'network-', 'Phiên', 'ưu tiên']) {
        expect(find.textContaining(jargon), findsNothing, reason: jargon);
      }
    });
  });

  group('Device page while the list is missing (item 18)', () {
    testWidgets('failed: a back button, the reason and Thử lại that loads again', (tester) async {
      _Devices.reachable = false;
      _Devices.loads = 0;
      await _openDevicePage(tester, _Devices.new);

      expect(find.byTooltip('Quay lại'), findsOneWidget);
      expect(find.text('Chưa tải được thiết bị'), findsOneWidget);

      _Devices.reachable = true;
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_Devices.loads, 2);
      expect(find.text('Cửa chính'), findsWidgets);

      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Tổng quan'), findsOneWidget);
    });

    testWidgets('still loading: the back button is there too', (tester) async {
      await _openDevicePage(tester, _NeverLoads.new);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Tổng quan'), findsOneWidget);
    });

    testWidgets('opened from a notification (nothing to go back to): back leads to Tổng quan', (tester) async {
      _Devices.reachable = false;
      await _openDevicePage(tester, _Devices.new, direct: true);

      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Tổng quan'), findsOneWidget);
    });
  });

  test('sign-in sessions carry the app name Ace (item 19)', () {
    expect(ClientInfo.current()['name'], startsWith('Ứng dụng Ace · '));
  });
}
