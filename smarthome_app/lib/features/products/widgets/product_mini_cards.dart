// The cards on Tổng quan and in a room. Each Product reads its capabilities
// into a ProductCardData (state, tone, scene, two facts) and ProductCard draws
// it (product_card.dart); a device without its own interface gets the
// generic card with an on/off switch. Properties are read by capability and
// property id, as on the Product pages.
import 'package:flutter/material.dart';

import '../../../core/widgets/widgets.dart';
import '../../../domain/models/device_model.dart';
import '../../dashboard/models/capability_model.dart';
import '../product_capability_query.dart';
import 'product_card.dart';
import 'product_page_kit.dart' show productProperty, productText;

typedef ProductCapabilityChanged = Future<void> Function(
    CapabilityModel capability, dynamic value);

class GenericProductMiniCard extends StatelessWidget {
  const GenericProductMiniCard({
    super.key,
    required this.device,
    required this.onTap,
    required this.onCapabilityChanged,
  });

  final DeviceModel device;
  final VoidCallback onTap;
  final ProductCapabilityChanged onCapabilityChanged;

  @override
  Widget build(BuildContext context) {
    final power = device.primaryOnOff;
    final online = device.status == DeviceStatus.online;
    final sensors = device.capabilities.where((capability) => capability.type == 'sensor');
    final range = device.capabilities.where((capability) => capability.type == 'range').firstOrNull;
    return DeviceCard(
      title: device.name,
      icon: device.icon,
      status: device.status,
      subtitle: power == null ? null : (device.isPrimaryOn ? 'Đang bật' : 'Đang tắt'),
      actionWidget: power != null && online
          ? NeuToggle(
              value: power.value as bool? ?? false,
              onChanged: (value) => onCapabilityChanged(power, value),
              width: 44,
              height: 24,
            )
          : null,
      // Up to two readings ("28.5°C"), else a level ("Độ sáng 80%").
      facts: sensors.isNotEmpty
          ? [for (final sensor in sensors.take(2)) productCapabilityValue(sensor, fallback: '—')]
          : [if (range != null) '${range.name} ${productCapabilityValue(range, fallback: '—')}'],
      isPrimaryOn: device.isPrimaryOn,
      onTap: onTap,
    );
  }
}

/// Cửa chính: the lock first, then the door and the PIN. Not locked is
/// worth a look (a room shows it as "Chưa khóa").
ProductCardData entranceCardData(DeviceModel device) {
  final lock = productText(productProperty(device, capabilityId: 'door_lock', propertyId: 'lock_state'));
  final door = productText(productProperty(device, capabilityId: 'door_position', propertyId: 'door_state'));
  final degrees = productProperty(device, capabilityId: 'door_position', propertyId: 'door_angle_degrees')?.value;
  final pin = productProperty(device, capabilityId: 'pin_authentication', propertyId: 'pin_configured')?.value;
  final locked = lock == 'locked';
  final ajar = door == 'open' || door == 'opening' || door == 'closing';
  return ProductCardData(
    scene: DoorScene(
      locked: locked,
      openDegrees: ajar ? (degrees is num && degrees > 0 ? degrees.toDouble() : 35.0) : 0.0,
    ),
    icon: switch (lock) {
      'locked' => Icons.lock_rounded,
      'fault' => Icons.error_outline_rounded,
      _ => Icons.lock_open_rounded,
    },
    eyebrow: 'CỬA CHÍNH',
    // Short enough for the card of a small phone; the dot shows the motion.
    status: switch (lock) {
      'locked' => 'Đã khóa',
      'unlocked' => 'Đã mở khóa',
      'locking' => 'Đang khóa',
      // "Đang mở khóa" does not fit a 360 dp phone's card.
      'unlocking' => 'Mở khóa…',
      'fault' => 'Khóa gặp lỗi',
      _ => 'Chưa rõ',
    },
    tone: switch (lock) {
      'locked' || '' => ProductTone.calm,
      'locking' || 'unlocking' => ProductTone.active,
      _ => ProductTone.attention,
    },
    facts: [
      switch (door) {
        'closed' => 'Cửa đóng',
        'open' => degrees is num && degrees > 0 ? 'Cửa mở ${degrees.round()}°' : 'Cửa mở',
        'opening' => 'Cửa đang mở',
        'closing' => 'Cửa đang đóng',
        _ => 'Cửa: chưa rõ',
      },
      if (pin == true) 'Có PIN' else if (pin == false) 'Chưa có PIN',
    ],
  );
}

/// Mái che: where the roof is, the rain and the mode.
ProductCardData roofCardData(DeviceModel device) {
  final rain = productProperty(device, capabilityId: 'rain_detection', propertyId: 'rain_detected')?.value;
  final movement = productText(productProperty(device, capabilityId: 'cover_controller', propertyId: 'movement'));
  final mode = productText(productProperty(device, capabilityId: 'roof_policy', propertyId: 'control_mode'));
  final moving = movement == 'opening' || movement == 'closing';
  return ProductCardData(
    scene: RoofScene(
      raining: rain == true,
      open: movement == 'open' || movement == 'opening',
      moving: moving,
    ),
    icon: Icons.roofing_rounded,
    eyebrow: 'MÁI CHE',
    status: switch (movement) {
      'open' => 'Đã mở',
      'closed' => 'Đã đóng',
      'opening' => 'Đang mở',
      'closing' => 'Đang đóng',
      _ => 'Chưa rõ',
    },
    tone: moving ? ProductTone.active : ProductTone.calm,
    facts: [
      if (rain is bool) rain ? 'Đang mưa' : 'Khô ráo',
      if (mode.isNotEmpty) mode == 'automatic' ? 'Tự động' : 'Thủ công',
    ],
  );
}

/// An toàn bếp: fire and gas alarms first, then a warning, a sensor fault or
/// the siren; the facts are the readings (the state already says fire or
/// safe). Everything a room counts as an alert is an alarm or worth a look.
ProductCardData hazardCardData(DeviceModel device) {
  final flame = productProperty(device, capabilityId: 'flame_detection', propertyId: 'flame_detected')?.value == true;
  final risk = productText(productProperty(device, capabilityId: 'hazard_controller', propertyId: 'risk_level'));
  final siren = productText(productProperty(device, capabilityId: 'alarm_siren', propertyId: 'audible_state'));
  final gas = productProperty(device, capabilityId: 'gas_measurement', propertyId: 'gas_level')?.value;
  final temperature = productProperty(device, capabilityId: 'temperature_measurement', propertyId: 'temperature')?.value;
  final danger = flame || risk == 'alarm' || risk == 'emergency';
  final caution = risk == 'warning' || risk == 'sensor_fault' || siren == 'sounding';
  final String status;
  if (danger) {
    status = flame ? 'Có lửa' : 'Báo động';
  } else if (risk == 'sensor_fault') {
    status = 'Cảm biến lỗi';
  } else if (risk == 'warning') {
    status = 'Cần chú ý';
  } else if (siren == 'sounding') {
    status = 'Còi đang kêu';
  } else {
    status = 'An toàn';
  }
  final IconData icon;
  if (flame) {
    icon = Icons.local_fire_department_rounded;
  } else if (danger || caution) {
    icon = Icons.warning_rounded;
  } else {
    icon = Icons.verified_user_rounded;
  }
  return ProductCardData(
    scene: KitchenScene(fire: flame, gasAlarm: danger && !flame),
    icon: icon,
    eyebrow: 'AN TOÀN BẾP',
    status: status,
    tone: danger
        ? ProductTone.alarm
        : caution
            ? ProductTone.attention
            : ProductTone.calm,
    facts: [
      gas is num ? 'Gas ${gas.round()}%' : 'Gas —',
      if (temperature is num) '${temperature.round()}°C',
    ],
    // "Cần chú ý" is the card's state; the home says what for.
    concern: !danger && risk == 'warning' ? 'Cảnh báo sớm' : null,
  );
}

/// Tưới cây: watering or resting, the soil and the water left in the tank.
/// An empty tank is worth a look even while the pump runs.
ProductCardData irrigationCardData(DeviceModel device) {
  final moisture = productProperty(device, capabilityId: 'soil_moisture_measurement', propertyId: 'moisture_level')?.value;
  final availability = productText(
    productProperty(device, capabilityId: 'water_level_measurement', propertyId: 'water_availability'),
  );
  final level = productProperty(device, capabilityId: 'water_level_measurement', propertyId: 'level_normalized')?.value;
  final pumping = productText(productProperty(device, capabilityId: 'irrigation_pump', propertyId: 'pump_output_state')) == 'running';
  // The tank: the measured level (0–100), else what the sensor says.
  final double? tank = level is num
      ? (level / 100).clamp(0.0, 1.0).toDouble()
      : switch (availability) {
          'available' => 0.8,
          'low' => 0.25,
          'empty' => 0.03,
          _ => null,
        };
  final soil = moisture is num ? 'Ẩm ${moisture.round()}%' : 'Ẩm —';
  final water = level is num
      ? 'Bể ${level.round()}%'
      : switch (availability) {
          'available' => 'Đủ nước',
          'low' => 'Bể sắp cạn',
          'empty' => 'Bể đã cạn',
          _ => 'Bể —',
        };
  final empty = availability == 'empty';
  // Little water left: that first, so it shows even on a narrow card.
  final lowWater = empty || availability == 'low' || (tank != null && tank < 0.2);
  return ProductCardData(
    scene: GardenScene(tankLevel: tank, watering: pumping),
    icon: pumping ? Icons.water_rounded : Icons.grass_rounded,
    eyebrow: 'TƯỚI CÂY',
    status: pumping ? 'Đang tưới' : 'Đang nghỉ',
    tone: empty
        ? ProductTone.attention
        : pumping
            ? ProductTone.active
            : ProductTone.calm,
    facts: lowWater ? [water, soil] : [soil, water],
    concern: empty ? 'Bể đã cạn' : null,
  );
}
