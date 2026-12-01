import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/core/utils/app_error_mapper.dart';
import 'package:smarthome_app/core/widgets/indicators/status_badge.dart';
import 'package:smarthome_app/data/datasources/remote/device_remote_data_source.dart';
import 'package:smarthome_app/data/models/dto/device_dto.dart';
import 'package:smarthome_app/data/models/dto/product_dto.dart';
import 'package:smarthome_app/domain/mappers/capability_assembler.dart';
import 'package:smarthome_app/domain/mappers/product_mapper.dart';
import 'package:smarthome_app/domain/models/device_model.dart';
import 'package:smarthome_app/domain/models/product_model.dart';
import 'package:smarthome_app/domain/models/ws_events.dart';
import 'package:smarthome_app/features/dashboard/models/capability_model.dart';
import 'package:smarthome_app/features/dashboard/models/operation_outcome.dart';
import 'package:smarthome_app/features/dashboard/repositories/device_repository.dart';

class _RecordingRemoteDataSource implements IDeviceRemoteDataSource {
  Map<String, dynamic>? lastOperation;
  String? lastReauthToken;
  String? lastDevicePin;

  /// Answers of GET /devices/:mac/operations/:id, one per poll.
  final List<Map<String, dynamic>> operationAnswers = [];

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
  }) async {
    lastOperation = {
      'mac': mac,
      'instance_id': instance,
      'operation_name': operationName,
      'input': input,
      'expected_state_version': expectedStateVersion,
      'idempotency_key': idempotencyKey,
    };
    lastReauthToken = reauthToken;
    lastDevicePin = devicePin;
    return {'success': true, 'operation_id': 'op-1', 'status': 'queued'};
  }

  @override
  Future<Map<String, dynamic>> getOperation(String mac, String operationId) async =>
      operationAnswers.isEmpty ? {'status': 'queued'} : operationAnswers.removeAt(0);

  @override
  Future<Map<String, dynamic>> createResourceSession(
    String mac,
    String instanceId,
    String resourceId, {
    String? reauthToken,
  }) async =>
      {'status': 'ready'};

  @override
  Future<Map<String, dynamic>> replaceCredential(
    String mac,
    String instanceId,
    String credentialName,
    String material, {
    String? label,
    String? reauthToken,
  }) async =>
      {'status': 'queued'};

  @override
  Future<List<DeviceDto>> getDevices() async => [];

  @override
  Future<List<ProductDto>> getProducts() async =>
      [ProductDto.fromJson(_productJson())];

  @override
  Future<DeviceDto> claimDevice(String mac, String secretKey, {String? name}) =>
      throw UnsupportedError('Not used');

  @override
  Future<DeviceDto> updateDeviceName(String mac, String name) =>
      throw UnsupportedError('Not used');

  @override
  Future<void> unpairDevice(String mac) async {}

  @override
  Future<void> setDeviceRoom(String mac, String? roomId) async {}
}

Map<String, dynamic> _productJson() => {
      'product_id': 'prod_entrance_controller',
      'catalog_revision': 3,
      'ui_profile': 'entrance_controller',
      'ui_profile_version': 1,
      'manufacturer': 'SmartHome XuanLam Ltd.',
      'model_name': 'Entrance Controller',
      'category': 'security',
      'firmware_compatibility': {
        'family': 'entrance_controller',
        'minimum_version': '2.0.0',
      },
      'connectivity_profiles': ['wifi', 'hub_node'],
      'presentation': {
        'display_name': 'Bộ Kiểm Soát Cửa Chính',
        'icon': 'door_front',
        'description': 'Điều khiển cửa',
      },
      'firmware_default_state': {
        'instances': {
          'main_lock': {
            'reported': {'lock_state': 'locked'},
          },
        },
      },
      'capability_instances': [
        {
          'capability_id': 'door_lock',
          'instance_id': 'main_lock',
          'semantic_role': 'entrance_lock',
          'presentation': {
            'display_name': 'Khóa cửa chính',
            'icon': 'lock',
            'section': 'controls',
            'order': 10,
          },
          'properties': [
            {
              'id': 'lock_state',
              'channel': 'reported',
              'path': 'instances.main_lock.reported.lock_state',
              'type': 'string',
              'enum': ['locked', 'unlocked'],
            },
            {
              'id': 'target_lock_state',
              'channel': 'desired',
              'path': 'instances.main_lock.desired.target_lock_state',
              'type': 'string',
              'enum': ['locked', 'unlocked'],
            },
          ],
          'operations': [
            {
              'id': 'lock',
              'permission': 'door.control',
              'risk': 'normal',
              'confirmation': 'none',
              'input': <String, dynamic>{},
              'ack_policy': {'reference': 'lock_state'},
              'effects': [
                {'property': 'target_lock_state', 'value': 'locked'},
              ],
              'presentation': {'label': 'Khóa cửa'},
            },
            {
              'id': 'unlock',
              'permission': 'door.control',
              'risk': 'sensitive',
              'confirmation': 'confirm',
              'input': <String, dynamic>{},
              'ack_policy': {'reference': 'lock_state'},
              'effects': [
                {'property': 'target_lock_state', 'value': 'unlocked'},
              ],
              'presentation': {'label': 'Mở khóa'},
            },
          ],
        },
      ],
    };

Map<String, dynamic> _deviceJson() => {
      'mac': 'aa:bb:cc:dd:ee:ff',
      'owner_id': 'owner-1',
      'name': 'Cửa chính',
      'product_id': 'prod_entrance_controller',
      'catalog_revision': 3,
      'permissions': ['door.control'],
      'role': 'owner',
      'network_id': 'network-1',
      'join_rank': 1,
      'topology_role': 'hub',
      'topology_epoch': 5,
      'topology_state': 'stable',
      'active_hub_mac': 'aa:bb:cc:dd:ee:ff',
      'transport_mode': 'hub',
      'shadow': {
        'is_online': true,
        'state_version': 7,
        'last_seen': '2026-08-04T00:00:00.000Z',
        'instances': {
          'main_lock': {
            'reported': {'lock_state': 'locked'},
          },
        },
        'diagnostics': {
          'system': {'rssi_dbm': -61},
        },
      },
    };

void main() {
  group('V2 catalog and shadow contract', () {
    test('parses published Product metadata without V1 aliases', () {
      final dto = ProductDto.fromJson(_productJson());
      final product = ProductMapper.fromDto(dto);

      expect(product.id, 'prod_entrance_controller');
      expect(product.catalogRevision, 3);
      expect(product.uiProfile, 'entrance_controller');
      expect(product.connectivityProfiles, contains('hub_node'));
      expect(product.firmwareDefaultState, contains('instances'));
      expect(product.capabilityInstances.single.instance, 'main_lock');
    });

    test('parses nested device shadow and canonicalizes MAC', () {
      final dto = DeviceDto.fromJson(_deviceJson());

      expect(dto.mac, 'AA:BB:CC:DD:EE:FF');
      expect(dto.stateVersion, 7);
      expect(
        (dto.instances['main_lock'] as Map)['reported'],
        {'lock_state': 'locked'},
      );
      expect(dto.permissions, ['door.control']);
      expect(dto.topologyRole, 'hub');
    });

    test('assembles only authorized operations and hides desired properties',
        () {
      final product =
          ProductMapper.fromDto(ProductDto.fromJson(_productJson()));
      final device = CapabilityAssembler.assemble(
        DeviceDto.fromJson(_deviceJson()),
        product,
      );

      expect(device.capabilities, hasLength(1));
      final lock = device.capabilities.single;
      expect(lock.id, 'lock_state');
      expect(lock.instance, 'main_lock');
      expect(lock.value, 'locked');
      expect(lock.operations.map((item) => item.operationName),
          ['lock', 'unlock']);
      expect(lock.properties['state_version'], 7);
      expect(device.rawState, {'lock_state': 'locked'});
    });

    test('removes controls when membership lacks the required permission', () {
      final raw = _deviceJson()..['permissions'] = <String>[];
      final product =
          ProductMapper.fromDto(ProductDto.fromJson(_productJson()));
      final device =
          CapabilityAssembler.assemble(DeviceDto.fromJson(raw), product);

      expect(device.capabilities.single.isReadOnly, isTrue);
      expect(device.capabilities.single.operations, isEmpty);
    });

    test('catalog constant stays read-only and ignores device telemetry', () {
      final product = ProductModel(
        id: 'prod_irrigation_manager',
        catalogRevision: 2,
        uiProfile: 'irrigation_manager',
        uiProfileVersion: 1,
        manufacturer: 'SmartHome XuanLam Ltd.',
        modelName: 'Irrigation Manager',
        displayName: 'Bộ tưới',
        firmwareFamily: 'irrigation_controller',
        connectivityProfiles: const ['wifi'],
        category: 'agriculture',
        icon: 'water_drop',
        description: 'Bộ tưới kiểm thử',
        firmwareDefaultState: const {},
        capabilityInstances: [
          CapabilityInstance.fromJson({
            'capability_id': 'irrigation_policy',
            'instance_id': 'irrigation_automation',
            'semantic_role': 'irrigation_policy',
            'presentation': {
              'display_name': 'Tự động tưới',
              'icon': 'automation',
              'section': 'controls',
              'order': 40,
            },
            'properties': [
              {
                'id': 'target_moisture',
                'channel': 'reported',
                'path':
                    'instances.irrigation_automation.reported.target_moisture',
                'type': 'number',
                'unit': 'normalized',
                'default': 50,
                'state_authority': 'product_catalog',
                'presentation': {
                  'ui_hint': 'firmware_note',
                  'label': 'Độ ẩm mục tiêu',
                },
              },
            ],
            'operations': [
              {
                'id': 'set_target',
                'permission': 'automation.manage',
                'risk': 'normal',
                'confirmation': 'none',
                'input': {
                  'target': {'type': 'number'},
                },
                'ack_policy': {'reference': 'target_moisture'},
                'effects': [
                  {
                    'property': 'target_moisture',
                    'value_from': 'input.target',
                  },
                ],
                'presentation': {'label': 'Đặt ngưỡng'},
              },
            ],
            'resources': <Map<String, dynamic>>[],
            'credentials': <Map<String, dynamic>>[],
          }),
        ],
      );
      final raw = _deviceJson()
        ..['product_id'] = 'prod_irrigation_manager'
        ..['permissions'] = ['automation.manage']
        ..['shadow'] = {
          'is_online': true,
          'state_version': 8,
          'instances': {
            'irrigation_automation': {
              'reported': {'target_moisture': 68.4},
            },
          },
          'diagnostics': <String, dynamic>{},
        };

      final device = CapabilityAssembler.assemble(
        DeviceDto.fromJson(raw),
        product,
      );
      final target = device.capabilities.single;

      expect(target.name, 'Độ ẩm mục tiêu');
      expect(target.type, 'sensor');
      expect(target.isReadOnly, isTrue);
      expect(target.operations, isEmpty);
      expect(target.value, 50);
      expect(target.properties['ui_hint'], 'firmware_note');
      expect(target.properties['state_authority'], 'product_catalog');
    });

    test('realtime initial state preserves authoritative REST permissions',
        () async {
      final product =
          ProductMapper.fromDto(ProductDto.fromJson(_productJson()));
      final restDevice = CapabilityAssembler.assemble(
        DeviceDto.fromJson(_deviceJson()),
        product,
      );
      final realtime = _deviceJson()
        ..['permissions'] = <String>[]
        ..['role'] = 'member'
        ..['shadow'] = {
          'is_online': true,
          'state_version': 8,
          'instances': {
            'main_lock': {
              'reported': {'lock_state': 'unlocked'},
            },
          },
          'diagnostics': <String, dynamic>{},
        };
      final repository = ApiDeviceRepository(_RecordingRemoteDataSource());

      final merged =
          await repository.mergeInitialState([restDevice], [realtime]);

      expect(merged.single.permissions, ['door.control']);
      expect(merged.single.membershipRole, 'owner');
      expect(merged.single.stateVersion, 8);
      expect(merged.single.capabilities.single.value, 'unlocked');
      expect(merged.single.capabilities.single.isReadOnly, isFalse);
    });
  });

  group('Primary activity semantics', () {
    DeviceModel deviceWith(List<CapabilityModel> capabilities) => DeviceModel(
          mac: 'AA:BB:CC:DD:EE:FF',
          ownerId: 'owner-1',
          name: 'Device',
          productId: 'product-1',
          icon: Icons.devices,
          status: DeviceStatus.online,
          rawState: const {},
          diagnostics: const {},
          capabilities: capabilities,
        );

    test('combines multiple safety signals instead of returning first false',
        () {
      final device = deviceWith(const [
        CapabilityModel(
          id: 'flame_detected',
          type: 'sensor',
          name: 'Flame',
          value: false,
          capabilityId: 'flame_detection',
          section: CapabilitySection.sensor,
        ),
        CapabilityModel(
          id: 'audible_state',
          type: 'sensor',
          name: 'Siren',
          value: 'sounding',
          capabilityId: 'alarm_siren',
          section: CapabilitySection.control,
        ),
      ]);

      expect(device.isPrimaryOn, isTrue);
    });

    test('recognizes the catalog V2 pump output running state', () {
      final device = deviceWith(const [
        CapabilityModel(
          id: 'pump_output_state',
          type: 'sensor',
          name: 'Pump',
          value: 'running',
          capabilityId: 'irrigation_pump',
          section: CapabilitySection.control,
        ),
      ]);

      expect(device.isPrimaryOn, isTrue);
    });

    test('boolean fallback checks every control capability', () {
      final device = deviceWith(const [
        CapabilityModel(
          id: 'first',
          type: 'on_off',
          name: 'First',
          value: false,
          section: CapabilitySection.control,
        ),
        CapabilityModel(
          id: 'second',
          type: 'on_off',
          name: 'Second',
          value: true,
          section: CapabilitySection.control,
        ),
      ]);

      expect(device.isPrimaryOn, isTrue);
    });
  });

  group('V2 operations', () {
    test(
        'prefers an explicitly requested zero-input action over a parameterized operation',
        () {
      const capability = CapabilityModel(
        id: 'audible_state',
        type: 'enum',
        name: 'Trạng thái còi',
        instance: 'main_siren',
        operations: [
          CapabilityOperationDescriptor(
            operationName: 'mute_siren',
            inputNames: ['duration_seconds'],
          ),
          CapabilityOperationDescriptor(operationName: 'resume_siren'),
        ],
      );

      final operation = capability.resolveOperation('resume');

      expect(operation.operationName, 'resume_siren');
      expect(operation.inputNames, isEmpty);
    });

    test('resolves the correct zero-input operation from the target value', () {
      const capability = CapabilityModel(
        id: 'lock_state',
        type: 'enum',
        name: 'Khóa cửa',
        instance: 'main_lock',
        operations: [
          CapabilityOperationDescriptor(operationName: 'lock'),
          CapabilityOperationDescriptor(
            operationName: 'unlock',
            risk: 'sensitive',
            confirmation: 'confirm',
          ),
        ],
      );

      expect(capability.resolveOperation('locked').operationName, 'lock');
      expect(capability.resolveOperation('unlocked').operationName, 'unlock');
    });

    test('sends instance, operation input, state fence and reauth token',
        () async {
      final remote = _RecordingRemoteDataSource();
      final repository = ApiDeviceRepository(remote);
      const capability = CapabilityModel(
        id: 'incident_state',
        type: 'enum',
        name: 'Vòng đời sự cố',
        instance: 'hazard',
        properties: {'state_version': 12},
        operations: [
          CapabilityOperationDescriptor(
            operationName: 'reset_incident',
            inputNames: ['incident_id'],
            risk: 'dangerous',
            confirmation: 'reauthenticate',
          ),
        ],
      );

      await repository.updateCapability(
        'AA:BB:CC:DD:EE:FF',
        capability,
        'incident-42',
        reauthToken: 'reauth-token',
      );

      expect(remote.lastOperation?['instance_id'], 'hazard');
      expect(remote.lastOperation?['operation_name'], 'reset_incident');
      expect(remote.lastOperation?['input'], {'incident_id': 'incident-42'});
      expect(remote.lastOperation?['expected_state_version'], 12);
      expect(remote.lastReauthToken, 'reauth-token');
    });

    test('a door PIN goes with the operation and the device answer is read back', () async {
      final remote = _RecordingRemoteDataSource();
      final repository = ApiDeviceRepository(remote);
      const capability = CapabilityModel(
        id: 'lock_state',
        type: 'enum',
        name: 'Khóa cửa',
        instance: 'main_lock',
        operations: [
          CapabilityOperationDescriptor(operationName: 'unlock', confirmation: 'confirm', devicePinLength: 6),
        ],
      );
      expect(capability.operations.single.needsDevicePin, isTrue);

      final operationId = await repository.updateCapability(
        'AA:BB:CC:DD:EE:FF',
        capability,
        'unlocking',
        devicePin: '135790',
      );
      expect(operationId, 'op-1');
      expect(remote.lastDevicePin, '135790');
      expect(remote.lastOperation?['input'], <String, dynamic>{});

      remote.operationAnswers.addAll([
        {'status': 'dispatched'},
        {
          'status': 'rejected',
          'reason_code': 'DEVICE_PIN_INVALID',
          'result': {'attempts_remaining': 2},
        },
      ]);
      final wrong = await repository.waitForOperation('AA:BB:CC:DD:EE:FF', 'op-1');
      expect(wrong?.succeeded, isFalse);
      expect(wrong?.attemptsRemaining, 2);
      expect(wrong?.failureMessage, 'Sai mã PIN, còn 2 lần thử');

      remote.operationAnswers.add({
        'status': 'succeeded',
        'result': {'relock_after_seconds': 30},
      });
      final opened = await repository.waitForOperation('AA:BB:CC:DD:EE:FF', 'op-1');
      expect(opened?.succeeded, isTrue);
      expect(opened?.relockAfterSeconds, 30);

      final silent = await repository.waitForOperation(
        'AA:BB:CC:DD:EE:FF',
        'op-1',
        timeout: const Duration(milliseconds: 500),
      );
      expect(silent, isNull, reason: 'no answer in time is not a failure');
    });

    test('the state shown before the device answers comes from the catalog effects', () {
      const mute = CapabilityOperationDescriptor(
        operationName: 'mute_siren',
        inputNames: ['duration_seconds'],
        effects: [
          {'type': 'expect_reported', 'property': 'audible_state', 'value': 'muted'},
        ],
      );
      const testSiren = CapabilityOperationDescriptor(
        operationName: 'test_siren',
        inputNames: ['duration_seconds'],
        effects: [
          {'type': 'create_event', 'property': 'events.siren_tested'},
        ],
      );
      const mode = CapabilityOperationDescriptor(
        operationName: 'set_control_mode',
        inputNames: ['mode'],
        effects: [
          {'type': 'expect_reported', 'property': 'control_mode', 'value_from': 'input.mode'},
        ],
      );
      // A duration is not the new state: muting shows "muted", never "60".
      expect(mute.expectedValue('audible_state', 60), 'muted');
      expect(testSiren.expectedValue('audible_state', 5), isNull);
      expect(mode.expectedValue('control_mode', 'automatic'), 'automatic');
      expect(mode.expectedValue('movement', 'automatic'), isNull);
    });

    test('the products the Gateway marks need the door PIN', () {
      final operation = CapabilityOperation.fromJson({
        'id': 'unlock',
        'confirmation': 'confirm',
        'device_pin': {'instance_id': 'pin_auth', 'credential': 'pin', 'length': 6},
      });
      expect(operation.devicePinLength, 6);
      expect(CapabilityOperation.fromJson({'id': 'lock', 'confirmation': 'none'}).devicePinLength, isNull);
    });

    test('a locked-out PIN says how long to wait', () {
      const outcome = DeviceOperationOutcome(
        status: 'rejected',
        reasonCode: 'DEVICE_PIN_INVALID',
        result: {'attempts_remaining': 0, 'lockout_seconds': 30},
      );
      expect(outcome.failureMessage, 'Sai mã PIN. Bàn phím và mở từ xa tạm khóa 30 giây.');
      expect(
        const DeviceOperationOutcome(status: 'rejected', reasonCode: 'UNSAFE_DOOR_POSITION').failureMessage,
        startsWith('Cửa chưa đóng hẳn'),
      );
    });
  });

  test('maps structured backend errors without a type cast crash', () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/devices'),
      response: Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(path: '/devices'),
        statusCode: 409,
        data: {
          'error': {
            'code': 'STATE_VERSION_CONFLICT',
            'message': 'State changed',
          },
        },
      ),
    );

    expect(
      AppErrorMapper.mapError(error),
      'Trạng thái thiết bị đã thay đổi. Vui lòng thử lại',
    );
  });

  test('maps V2 resource errors and parses credential realtime status', () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/resource-sessions'),
      response: Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(path: '/resource-sessions'),
        statusCode: 403,
        data: {
          'error': {
            'code': 'RESOURCE_FORBIDDEN',
            'message': 'Permission denied',
          },
        },
      ),
    );
    final event = WsEventParser.parse(
      '{"event":"credential_status","mac":"AA:BB:CC:DD:EE:FF",'
      '"payload":{"status":"applied"},"timestamp":"2026-08-04T00:00:00Z"}',
    );

    expect(
      AppErrorMapper.mapError(error),
      'Bạn không có quyền dùng tính năng này của thiết bị',
    );
    expect(event, isA<CredentialStatusEvent>());
    expect((event as CredentialStatusEvent).payload['status'], 'applied');
  });

  test('parses sanitized physical device events from realtime transport', () {
    final event = WsEventParser.parse(
      '{"event":"device_event","mac":"aa:bb:cc:dd:ee:ff",'
      '"payload":{"event_id":"event-1","instance_id":"pin_auth",'
      '"event_name":"pin_access_denied","severity":"warning",'
      '"data":{"attempts_remaining":2}},'
      '"timestamp":"2026-08-14T00:00:00Z"}',
    );

    expect(event, isA<DeviceEventEvent>());
    final physicalEvent = event as DeviceEventEvent;
    expect(physicalEvent.mac, 'AA:BB:CC:DD:EE:FF');
    expect(physicalEvent.payload['event_name'], 'pin_access_denied');
    expect(
      (physicalEvent.payload['data'] as Map)['attempts_remaining'],
      2,
    );
  });
}
