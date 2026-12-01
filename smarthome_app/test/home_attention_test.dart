import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/core/widgets/widgets.dart';
import 'package:smarthome_app/domain/models/device_model.dart';
import 'package:smarthome_app/features/dashboard/models/capability_model.dart';
import 'package:smarthome_app/features/dashboard/widgets/home_hero_card.dart' show HomeSummary;
import 'package:smarthome_app/features/products/product_ui_profile.dart';

var _macs = 0;

DeviceModel _device(String name, String profile, List<CapabilityModel> capabilities,
    {DeviceStatus status = DeviceStatus.online}) {
  _macs += 1;
  return DeviceModel(
    mac: 'AA:BB:CC:00:01:${_macs.toRadixString(16).padLeft(2, '0').toUpperCase()}',
    ownerId: 'owner',
    name: name,
    productId: 'prod_$profile',
    uiProfile: profile,
    icon: Icons.devices_other,
    status: status,
    rawState: const {},
    diagnostics: const {},
    capabilities: capabilities,
  );
}

CapabilityModel _value(String capabilityId, String id, Object value) =>
    CapabilityModel(id: id, type: 'sensor', name: id, value: value, isReadOnly: true, capabilityId: capabilityId);

DeviceModel _door(String name, String lock, {DeviceStatus status = DeviceStatus.online}) =>
    _device(name, ProductUiProfile.entranceController, [_value('door_lock', 'lock_state', lock)], status: status);

DeviceModel _garden(String water) => _device('Tưới vườn', ProductUiProfile.irrigationManager, [
      _value('water_level_measurement', 'water_availability', water),
    ]);

DeviceModel _kitchen(String risk) => _device('Bếp', ProductUiProfile.hazardMonitor, [
      _value('hazard_controller', 'risk_level', risk),
    ]);

void main() {
  test('one device worth a look is named with what is wrong', () {
    expect(HomeSummary.of([_door('Virtual Device 14-2', 'unlocked'), _door('Cửa sau', 'locked')]).headline,
        'Đã mở khóa · Virtual Device 14-2');
    expect(HomeSummary.of([_door('Cửa chính', 'fault')]).headline, 'Khóa gặp lỗi · Cửa chính');
    expect(HomeSummary.of([_garden('empty')]).headline, 'Bể đã cạn · Tưới vườn',
        reason: 'the garden card says "Đang nghỉ"; the home says why it needs a look');
    expect(HomeSummary.of([_kitchen('warning')]).headline, 'Cảnh báo sớm · Bếp');
  });

  test('several are counted, and calm or unreachable devices are not worth a look', () {
    final two = HomeSummary.of([_door('Cửa chính', 'unlocked'), _garden('empty')]);
    expect((two.attention, two.headline), (2, '2 thiết bị cần chú ý'));
    expect(HomeSummary.of([_door('Cửa chính', 'locked'), _garden('low'), _kitchen('normal')]).headline,
        'Mọi thứ đều ổn');
    final away = HomeSummary.of([_door('Cửa chính', 'unlocked', status: DeviceStatus.offline)]);
    expect((away.attention, away.headline), (0, '1 thiết bị mất kết nối'));
  });

  test('a summary made by hand without the name still reads', () {
    const summary = HomeSummary(total: 2, online: 2, offline: 0, alarms: 0, attention: 1, hubs: 0);
    expect(summary.headline, '1 thiết bị cần chú ý');
  });
}
