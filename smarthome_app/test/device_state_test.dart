import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/core/network/websocket_client.dart';
import 'package:smarthome_app/core/utils/app_error_mapper.dart';
import 'package:smarthome_app/core/widgets/widgets.dart';
import 'package:smarthome_app/domain/models/device_model.dart';
import 'package:smarthome_app/domain/models/ws_events.dart';
import 'package:smarthome_app/features/dashboard/models/capability_model.dart';
import 'package:smarthome_app/features/dashboard/providers/devices_provider.dart';
import 'package:smarthome_app/features/dashboard/providers/realtime_provider.dart';
import 'package:smarthome_app/features/dashboard/repositories/device_repository.dart';
import 'package:smarthome_app/features/dashboard/repositories/realtime_repository.dart';

const _roof = 'AA:00:00:00:00:01';
const _garden = 'AA:00:00:00:00:02';

const _mode = CapabilityModel(
  id: 'mode',
  type: 'enum',
  name: 'Chế độ',
  value: 'auto',
  instance: 'main',
  properties: {
    'options': ['auto', 'open', 'closed'],
  },
  operations: [CapabilityOperationDescriptor(operationName: 'set_mode')],
);

DeviceModel _device(String mac, {int version = 1, Map<String, dynamic> state = const {}}) => DeviceModel(
      mac: mac,
      ownerId: 'owner',
      name: mac == _roof ? 'Mái che' : 'Tưới cây',
      productId: 'product',
      icon: Icons.home,
      status: DeviceStatus.online,
      stateVersion: version,
      rawState: state,
      diagnostics: const {},
      capabilities: const [_mode],
    );

/// The server side of the device list. Merging telemetry or a snapshot waits
/// for the product catalog in the app; here it waits for [catalog].
class _Repo implements IDeviceRepository {
  _Repo(this.devices);

  List<DeviceModel> devices;
  Object? loadError;
  Completer<void>? catalog;
  Completer<void>? snapshotCatalog;
  Completer<String?>? sending;

  @override
  Future<List<DeviceModel>> getDevices() async {
    if (loadError != null) throw loadError!;
    return devices;
  }

  /// Telemetry: `{'state_version': n, 'state': {...}}`, only what changed.
  @override
  Future<DeviceModel> mergeDeviceTelemetry(DeviceModel device, Map<String, dynamic> payload) async {
    await catalog?.future;
    final version = payload['state_version'] as int;
    if (version <= device.stateVersion) return device;
    return device.copyWith(
      stateVersion: version,
      rawState: {...device.rawState, ...payload['state'] as Map<String, dynamic>},
    );
  }

  @override
  Future<List<DeviceModel>> mergeInitialState(List<DeviceModel> restDevices, List<dynamic> rawDevices) async {
    await snapshotCatalog?.future;
    final byMac = {for (final raw in rawDevices.cast<Map<String, dynamic>>()) raw['mac'] as String: raw};
    return [
      for (final device in restDevices)
        if (byMac[device.mac] case final raw?)
          device.copyWith(stateVersion: raw['state_version'] as int, rawState: raw['state'] as Map<String, dynamic>)
        else
          device,
    ];
  }

  @override
  Future<String?> updateCapability(String mac, CapabilityModel capability, dynamic value,
          {String? reauthToken, String? devicePin}) =>
      sending?.future ?? Future.value('operation-1');

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

TelemetryEvent _telemetry(String mac, int version, Map<String, dynamic> state) => TelemetryEvent(
      mac: mac,
      payload: {'state_version': version, 'state': state},
      timestamp: '2026-12-01T07:00:00Z',
    );

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// The app's device list over [repo], loaded (or failed, with [repo.loadError]).
Future<(ProviderContainer, _Realtime)> _open(_Repo repo) async {
  final realtime = _Realtime();
  final app = ProviderContainer(
    overrides: [
      deviceRepositoryProvider.overrideWithValue(repo),
      realtimeRepositoryProvider.overrideWithValue(realtime),
    ],
  );
  addTearDown(app.dispose);
  final keep = app.listen(devicesProvider, (_, __) {}, fireImmediately: true);
  addTearDown(keep.close);
  try {
    await app.read(devicesProvider.future);
  } catch (_) {}
  return (app, realtime);
}

DeviceModel _shown(ProviderContainer app, String mac) =>
    app.read(devicesProvider).requireValue.firstWhere((device) => device.mac == mac);

void main() {
  group('Device state from the live connection (item 4)', () {
    test('two devices reporting at the same moment both show their new state', () async {
      final repo = _Repo([_device(_roof), _device(_garden)]);
      final (app, realtime) = await _open(repo);
      repo.catalog = Completer<void>();

      realtime.emit(_telemetry(_roof, 2, {'position': 'closed'}));
      realtime.emit(_telemetry(_garden, 2, {'pump': 'on'}));
      repo.catalog!.complete();
      await _settle();

      expect(_shown(app, _roof).rawState['position'], 'closed', reason: 'not undone by the garden message');
      expect(_shown(app, _garden).rawState['pump'], 'on');
    });

    test('two messages from one device in a row keep both changes', () async {
      final repo = _Repo([_device(_roof)]);
      final (app, realtime) = await _open(repo);
      repo.catalog = Completer<void>();

      realtime.emit(_telemetry(_roof, 2, {'position': 'closed'}));
      realtime.emit(_telemetry(_roof, 3, {'rain': true}));
      repo.catalog!.complete();
      await _settle();

      final roof = _shown(app, _roof);
      expect(roof.stateVersion, 3);
      expect(roof.rawState, {'position': 'closed', 'rain': true});
    });

    test('an older message arriving late changes nothing', () async {
      final repo = _Repo([_device(_roof, version: 5, state: {'position': 'open'})]);
      final (app, realtime) = await _open(repo);

      realtime.emit(_telemetry(_roof, 4, {'position': 'closed'}));
      await _settle();

      expect(_shown(app, _roof).rawState['position'], 'open');
    });

    test('the full state sent on reconnecting does not undo newer messages', () async {
      final repo = _Repo([_device(_roof), _device(_garden)]);
      final (app, realtime) = await _open(repo);
      repo.snapshotCatalog = Completer<void>();

      realtime.emit(InitialStateEvent([
        {'mac': _roof, 'state_version': 6, 'state': {'position': 'half'}},
        {'mac': _garden, 'state_version': 3, 'state': {'pump': 'off'}},
      ]));
      realtime.emit(_telemetry(_roof, 7, {'position': 'closed'}));
      await _settle();
      repo.snapshotCatalog!.complete();
      await _settle();

      expect(_shown(app, _roof).stateVersion, 7, reason: 'the message is newer than the snapshot');
      expect(_shown(app, _roof).rawState['position'], 'closed');
      expect(_shown(app, _garden).rawState, {'pump': 'off'}, reason: 'unchanged meanwhile: takes the snapshot');
    });

    test('a list that could not load loads again once the connection is back', () async {
      final repo = _Repo([_device(_roof)])..loadError = Exception('offline');
      final (app, realtime) = await _open(repo);
      expect(app.read(devicesProvider).hasError, isTrue);

      repo.loadError = null;
      realtime.emit(InitialStateEvent(const []));
      await _settle();

      expect(app.read(devicesProvider).hasError, isFalse);
      expect(_shown(app, _roof).name, 'Mái che');
    });
  });

  group('Commands (items 5 and 6)', () {
    test('a command that fails puts back only its own value', () async {
      final repo = _Repo([_device(_roof), _device(_garden)]);
      final (app, realtime) = await _open(repo);
      final devices = app.read(devicesProvider.notifier);
      repo.sending = Completer<String?>();

      final command = devices.updateCapability(_roof, _mode, 'open');
      expect(_shown(app, _roof).capabilities.single.value, 'open', reason: 'shown at once');

      realtime.emit(_telemetry(_garden, 2, {'pump': 'on'}));
      await _settle();
      repo.sending!.completeError(Exception('offline'));
      await expectLater(command, throwsException);

      expect(_shown(app, _roof).capabilities.single.value, 'auto', reason: 'the failed command is put back');
      expect(_shown(app, _garden).rawState['pump'], 'on', reason: 'what the garden reported meanwhile stays');
    });

    test('while the list is not loaded, the command is not sent and the user is told', () async {
      final repo = _Repo([])..loadError = Exception('offline');
      final (app, _) = await _open(repo);

      Object? error;
      try {
        await app.read(devicesProvider.notifier).updateCapability(_roof, _mode, 'open');
      } catch (caught) {
        error = caught;
      }

      expect(error, isA<DeviceCommandNotSent>());
      expect(AppErrorMapper.mapError(error),
          'Danh sách thiết bị chưa tải xong nên lệnh chưa được gửi. Hãy thử lại sau giây lát.');
    });

    test('a device no longer in the list: not sent, said in plain words', () async {
      final (app, _) = await _open(_Repo([_device(_garden)]));

      await expectLater(
        app.read(devicesProvider.notifier).updateCapability(_roof, _mode, 'open'),
        throwsA(isA<DeviceCommandNotSent>()
            .having((e) => AppErrorMapper.mapError(e), 'message', startsWith('Không còn thấy thiết bị này'))),
      );
    });
  });
}
