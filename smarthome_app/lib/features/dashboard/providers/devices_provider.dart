import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../../domain/models/device_model.dart';
import '../repositories/device_repository.dart';
import '../../../data/datasources/remote/device_remote_data_source.dart';
import 'realtime_provider.dart';
import '../../../domain/models/ws_events.dart';
import 'dart:async';
import '../../../domain/models/device_topology.dart';
import '../models/capability_model.dart';
import '../models/operation_outcome.dart';
import '../../../domain/models/product_model.dart';

part 'devices_provider.g.dart';

@Riverpod(keepAlive: true)
IDeviceRepository deviceRepository(Ref ref) {
  final remoteDataSource = ref.watch(deviceRemoteDataSourceProvider);
  final repo = ApiDeviceRepository(remoteDataSource);
  ref.onDispose(() => repo.dispose());
  return repo;
}

@riverpod
class Devices extends _$Devices {
  StreamSubscription<WsEvent>? _realtimeSub;
  final Map<String, TopologyUpdatedEvent> _pendingTopologyEvents = {};
  InitialStateEvent? _pendingInitialState;
  int _initialStateRevision = 0;

  /// False once the provider is disposed: a late device answer changes nothing.
  bool _alive = true;

  @override
  FutureOr<List<DeviceModel>> build() async {
    _alive = true;
    final repo = ref.read(deviceRepositoryProvider);
    final realtimeRepo = ref.watch(realtimeRepositoryProvider);

    _realtimeSub?.cancel();
    _realtimeSub = realtimeRepo.eventStream.listen((event) {
      if (event is InitialStateEvent) {
        _handleInitialState(event);
      } else if (event is TelemetryEvent) {
        _handleTelemetry(event);
      } else if (event is DeviceStatusEvent) {
        _handleDeviceStatus(event);
      } else if (event is TopologyUpdatedEvent) {
        _handleTopologyUpdated(event);
      } else if (event is DeviceAccessEvent) {
        // A device was shared with or withdrawn from this account: reload the
        // list (and with it roles and permissions) from the server.
        ref.invalidateSelf();
      }
      // Operation status events can be surfaced by a dedicated activity UI.
    });

    ref.onDispose(() {
      _alive = false;
      _realtimeSub?.cancel();
    });

    var devices = await repo.getDevices();
    while (_pendingInitialState != null) {
      final pending = _pendingInitialState!;
      _pendingInitialState = null;
      devices = await repo.mergeInitialState(devices, pending.rawDevices);
    }
    return _applyPendingTopology(devices);
  }

  void _handleInitialState(InitialStateEvent event) async {
    final revision = ++_initialStateRevision;
    final currentState = state.valueOrNull;
    if (currentState == null) {
      if (state.hasError) {
        // The list could not be loaded (offline, server off) and the live
        // connection has just signed in again: the server answers, load it.
        ref.invalidateSelf();
        return;
      }
      // REST is still loading. Keep only the newest snapshot and merge it once
      // PostgreSQL ownership/permission metadata is available.
      _pendingInitialState = event;
      return;
    }

    final repo = ref.read(deviceRepositoryProvider);
    final updatedDevices =
        await repo.mergeInitialState(currentState, event.rawDevices);

    if (revision != _initialStateRevision || !_alive) return;
    final now = state.valueOrNull;
    if (now == null) return;
    state = AsyncData(_applyPendingTopology(_settle(currentState, updatedDevices, now)));
  }

  /// [snapshot] was merged from [before]; [now] is the list after that wait.
  /// A device that changed meanwhile (newer telemetry, a command shown early)
  /// keeps its state unless the snapshot is newer; the others take the snapshot.
  static List<DeviceModel> _settle(
    List<DeviceModel> before,
    List<DeviceModel> snapshot,
    List<DeviceModel> now,
  ) {
    final was = {for (final device in before) device.mac: device};
    final fresh = {for (final device in snapshot) device.mac: device};
    return [
      for (final device in now)
        switch (fresh[device.mac]) {
          final merged? when identical(was[device.mac], device) || merged.stateVersion > device.stateVersion =>
            merged,
          _ => device,
        },
    ];
  }

  /// Applies one telemetry message. Merging waits (the product catalog), and
  /// meanwhile another message, a command shown early or a reload may change
  /// the list: the result goes into the list as it is then, and when this
  /// device itself changed, the message is merged again onto its new state.
  /// Otherwise two messages read the same old list and the later one undoes
  /// the earlier, like two people copying the same old page.
  Future<void> _handleTelemetry(TelemetryEvent event) async {
    final repo = ref.read(deviceRepositoryProvider);
    for (var attempt = 0; attempt < 5 && _alive; attempt++) {
      final device = state.valueOrNull?.where((d) => d.mac == event.mac).firstOrNull;
      if (device == null) return;
      final merged = await repo.mergeDeviceTelemetry(device, event.payload);
      final devices = state.valueOrNull;
      if (!_alive || devices == null) return;
      final index = devices.indexWhere((d) => d.mac == event.mac);
      if (index < 0) return;
      if (!identical(devices[index], device)) continue;
      if (identical(merged, device)) return;
      state = AsyncData(List.of(devices)..[index] = merged);
      return;
    }
  }

  void _handleDeviceStatus(DeviceStatusEvent event) {
    final currentState = state.valueOrNull;
    if (currentState == null) return;

    final index = currentState.indexWhere((d) => d.mac == event.mac);
    if (index == -1) return;

    final device = currentState[index];
    final repo = ref.read(deviceRepositoryProvider);

    final newDevice = repo.updateDeviceStatus(device, event.isOnline);

    final newState = List<DeviceModel>.from(currentState);
    newState[index] = newDevice;
    state = AsyncData(newState);
  }

  void _handleTopologyUpdated(TopologyUpdatedEvent event) {
    if (event.networkId.isEmpty) return;
    final pending = _pendingTopologyEvents[event.networkId];
    if (pending != null && event.epoch < pending.epoch) return;
    _pendingTopologyEvents[event.networkId] = event;

    final currentState = state.valueOrNull;
    if (currentState == null) return;
    state = AsyncData(_applyTopologyEvent(currentState, event));
  }

  List<DeviceModel> _applyPendingTopology(List<DeviceModel> devices) {
    var result = devices;
    final ordered = _pendingTopologyEvents.values.toList()
      ..sort((left, right) => left.epoch.compareTo(right.epoch));
    for (final event in ordered) {
      result = _applyTopologyEvent(result, event);
    }
    return result;
  }

  List<DeviceModel> _applyTopologyEvent(
    List<DeviceModel> devices,
    TopologyUpdatedEvent event,
  ) {
    final members = {
      for (final member in event.members) member.mac: member,
    };
    final removedMac = event.removedMac;
    final topologyState = DeviceTopologyState.fromWire(event.state);

    return devices.where((device) {
      if (removedMac == null || device.mac != removedMac) return true;
      final current = device.topology;
      return current != null &&
          (current.networkId != event.networkId || current.epoch > event.epoch);
    }).map((device) {
      final member = members[device.mac];
      if (member == null) return device;
      final current = device.topology;
      if (current != null &&
          current.networkId == event.networkId &&
          current.epoch > event.epoch) {
        return device;
      }

      final role = DeviceTopologyRole.fromWire(member.role);
      final transportMode = role == DeviceTopologyRole.hub
          ? DeviceTransportMode.hub
          : topologyState == DeviceTopologyState.stable
              ? DeviceTransportMode.relay
              : DeviceTransportMode.directFallback;
      return device.copyWith(
        topology: DeviceTopology(
          networkId: event.networkId,
          role: role,
          epoch: event.epoch,
          state: topologyState,
          transportMode: transportMode,
          joinRank: member.joinRank,
          activeHubMac: event.activeHubMac,
          lastTransportChange: event.timestamp,
        ),
      );
    }).toList();
  }

  /// Values shown before the device answered, by operation id. A refused
  /// command changes nothing on the device, so no telemetry would correct
  /// them: [waitForOperation] puts them back.
  final Map<String, _ShownEarly> _shownEarly = {};

  /// Sends one operation and shows the state it leads to at once; returns the
  /// operation id. What is shown: the state the caller asked for (e.g.
  /// 'opening') for an operation without input, else what the catalog says
  /// the operation leads to (mute → muted, set_control_mode → the mode). A
  /// door PIN operation shows nothing early: the door may refuse the PIN.
  ///
  /// Throws [DeviceCommandNotSent] when nothing could be sent (the list is not
  /// loaded, the device or the function is gone). When sending fails, only
  /// this value is put back: what other devices reported meanwhile stays.
  Future<String?> updateCapability(
      String mac, CapabilityModel capability, dynamic value,
      {String? reauthToken, String? devicePin}) async {
    final devices = state.valueOrNull;
    if (devices == null) {
      throw const DeviceCommandNotSent(
          'Danh sách thiết bị chưa tải xong nên lệnh chưa được gửi. Hãy thử lại sau giây lát.');
    }
    final device = devices.where((item) => item.mac == mac).firstOrNull;
    if (device == null) {
      throw const DeviceCommandNotSent(
          'Không còn thấy thiết bị này trong danh sách nên lệnh chưa được gửi. Hãy tải lại danh sách.');
    }
    bool isTarget(CapabilityModel cap) => cap.id == capability.id && cap.instance == capability.instance;
    final currentCapability = device.capabilities.where(isTarget).firstOrNull;
    if (currentCapability == null) {
      throw const DeviceCommandNotSent(
          'Thiết bị không còn chức năng này nên lệnh chưa được gửi. Hãy tải lại danh sách.');
    }

    final selectedOperation = capability.resolveOperation(value);
    final allowedValues = capability.properties['options'];
    final dynamic shown = devicePin != null
        ? null
        : selectedOperation.inputNames.isEmpty
            ? (allowedValues is List && allowedValues.contains(value) ? value : null)
            : selectedOperation.expectedValue(capability.id, value);
    final _ShownEarly early = (
      mac: mac,
      instance: capability.instance,
      property: capability.id,
      shown: shown,
      previous: currentCapability.value,
    );

    // Shown at once; the device's answer (or telemetry) confirms or corrects it.
    if (shown != null) {
      state = AsyncData([
        for (final item in devices)
          item.mac != mac
              ? item
              : item.copyWith(
                  capabilities: [
                    for (final cap in item.capabilities) isTarget(cap) ? cap.copyWith(value: shown) : cap,
                  ],
                  rawState: {...item.rawState, capability.id: shown},
                ),
      ]);
    }

    try {
      // Keep the exact operation selected by the caller (specialized product
      // panels intentionally narrow this list), while refreshing volatile
      // metadata such as the current state-version fence.
      final operationId = await ref.read(deviceRepositoryProvider).updateCapability(
            mac,
            capability.copyWith(
              properties: currentCapability.properties,
              operations: [selectedOperation],
            ),
            value,
            reauthToken: reauthToken,
            devicePin: devicePin,
          );
      if (operationId != null && shown != null) _shownEarly[operationId] = early;
      return operationId;
    } catch (_) {
      if (_alive && shown != null) _restore(early);
      rethrow;
    }
  }

  /// What the device answered for [operationId] (null: no answer in time).
  /// A refusal puts back what the screen showed before the command.
  Future<DeviceOperationOutcome?> waitForOperation(String mac, String operationId) async {
    final repo = ref.read(deviceRepositoryProvider);
    final outcome = await repo.waitForOperation(mac, operationId);
    final early = _shownEarly.remove(operationId);
    if (_alive && early != null && outcome != null && !outcome.succeeded) _restore(early);
    return outcome;
  }

  /// Puts [early.previous] back unless the device reported a newer value meanwhile.
  void _restore(_ShownEarly early) {
    final devices = state.valueOrNull;
    if (devices == null) return;
    state = AsyncData([
      for (final device in devices)
        if (device.mac != early.mac)
          device
        else
          device.copyWith(
            capabilities: [
              for (final cap in device.capabilities)
                cap.id == early.property && cap.instance == early.instance && cap.value == early.shown
                    ? cap.copyWith(value: early.previous)
                    : cap,
            ],
            rawState: device.rawState[early.property] == early.shown
                ? {...device.rawState, early.property: early.previous}
                : device.rawState,
          ),
    ]);
  }

  /// Adds a device and, when [roomId] is given, puts it in that room.
  /// Returns false when the device was added but could not be placed.
  Future<bool> claimDevice(String mac, String secretKey,
      {String? name, String? roomId}) async {
    final repo = ref.read(deviceRepositoryProvider);
    await repo.claimDevice(mac, secretKey, name: name);
    var placed = true;
    if (roomId != null) {
      try {
        await repo.setDeviceRoom(mac, roomId);
      } catch (_) {
        placed = false;
      }
    }
    // Refresh danh sách sau khi claim thành công
    ref.invalidateSelf();
    return placed;
  }

  Future<Map<String, dynamic>> createResourceSession(
    String mac,
    DeviceResourceDefinition resource, {
    String? reauthToken,
  }) =>
      ref.read(deviceRepositoryProvider).createResourceSession(
            mac,
            resource,
            reauthToken: reauthToken,
          );

  Future<Map<String, dynamic>> replaceCredential(
    String mac,
    DeviceCredentialDefinition credential,
    String material, {
    String? reauthToken,
  }) =>
      ref.read(deviceRepositoryProvider).replaceCredential(
            mac,
            credential,
            material,
            reauthToken: reauthToken,
          );

  Future<void> renameDevice(String mac, String name) async {
    final repo = ref.read(deviceRepositoryProvider);
    await repo.updateDeviceName(mac, name);
    // Optimistic Update hoặc Invalidate
    ref.invalidateSelf();
  }

  Future<void> unpairDevice(String mac) async {
    final repo = ref.read(deviceRepositoryProvider);
    await repo.unpairDevice(mac);
    // Xóa khỏi danh sách hiện tại hoặc Invalidate
    ref.invalidateSelf();
  }

  /// Moves a device into one of this account's rooms (null = no room).
  /// Applied locally first; restored if the server refuses.
  Future<void> moveToRoom(String mac, String? roomId) async {
    final previous = state.valueOrNull;
    if (previous != null) {
      state = AsyncData([
        for (final device in previous)
          device.mac == mac
              ? device.copyWith(roomId: roomId, clearRoom: roomId == null)
              : device,
      ]);
    }
    try {
      await ref.read(deviceRepositoryProvider).setDeviceRoom(mac, roomId);
    } catch (_) {
      final current = state.valueOrNull;
      if (previous != null && current != null) {
        final before = {for (final device in previous) device.mac: device.roomId};
        state = AsyncData([
          for (final device in current)
            device.mac == mac
                ? device.copyWith(roomId: before[mac], clearRoom: before[mac] == null)
                : device,
        ]);
      }
      rethrow;
    }
  }

  /// Clears the room of every device that was in [roomId] (after the room is
  /// deleted on the server, which already did the same there).
  void forgetRoom(String roomId) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData([
      for (final device in current)
        device.roomId == roomId ? device.copyWith(clearRoom: true) : device,
    ]);
  }

  /// Applies a room layout already saved on the server (mac → room id).
  void applyRooms(Map<String, String> roomByMac) {
    final current = state.valueOrNull;
    if (current == null || roomByMac.isEmpty) return;
    state = AsyncData([
      for (final device in current)
        roomByMac.containsKey(device.mac)
            ? device.copyWith(roomId: roomByMac[device.mac])
            : device,
    ]);
  }
}

/// A value shown before the device answered (see [Devices.updateCapability]).
typedef _ShownEarly = ({String mac, String instance, String property, dynamic shown, dynamic previous});

/// A command the app did not send, with the reason in the user's words
/// (shown as is by AppErrorMapper).
class DeviceCommandNotSent implements Exception {
  const DeviceCommandNotSent(this.message);

  final String message;

  @override
  String toString() => message;
}
