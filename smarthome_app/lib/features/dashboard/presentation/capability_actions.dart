import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_error_mapper.dart';
import '../../../core/widgets/widgets.dart';
import '../../../domain/models/device_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/capability_model.dart';
import '../models/operation_outcome.dart';
import '../providers/devices_provider.dart';

/// Runs one device operation the way the catalog asks: a plain call, a yes/no
/// confirmation first, the account password first, or the door PIN (opening
/// a door from the app; the door itself checks it). Then it waits for what
/// the device answers: a refused command is put back on screen with the
/// reason, instead of showing a state the device never reached. Errors are
/// shown as a snackbar. Used by the device page and room quick controls.
Future<void> applyCapabilityChange(
  BuildContext context,
  WidgetRef ref,
  DeviceModel device,
  CapabilityModel capability,
  dynamic value,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final devices = ref.read(devicesProvider.notifier);
  try {
    final operation = capability.resolveOperation(value);
    if (operation.needsDevicePin) {
      await _runWithDevicePin(context, devices, device, capability, value, operation);
      return;
    }
    String? reauthToken;

    if (operation.confirmation == 'confirm') {
      final confirmed = await _confirmOperation(context, operation);
      if (!confirmed) return;
    } else if (operation.confirmation == 'reauthenticate') {
      final password = await requestOwnerPassword(context, operation);
      if (password == null) return;
      reauthToken = await ref.read(authRepositoryProvider).reauthenticate(password);
    }

    final operationId = await devices.updateCapability(
      device.mac,
      capability,
      value,
      reauthToken: reauthToken,
    );
    if (operationId == null) return;
    // A refusal is put back on screen by the provider; say why.
    final outcome = await devices.waitForOperation(device.mac, operationId);
    if (outcome != null && !outcome.succeeded) {
      messenger.showSnackBar(SnackBar(content: Text(outcome.failureMessage)));
    }
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text(AppErrorMapper.mapError(error))),
    );
  }
}

/// Opening a door: the PIN typed here goes sealed to the door, which checks
/// it with the keypad's own attempts and lockout. A wrong PIN with tries left
/// asks again.
Future<void> _runWithDevicePin(
  BuildContext context,
  Devices devices,
  DeviceModel device,
  CapabilityModel capability,
  dynamic value,
  CapabilityOperationDescriptor operation,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (_pinConfigured(device) == false) {
    messenger.showSnackBar(const SnackBar(
      content: Text('Cửa chưa có mã PIN. Hãy đặt "Mã PIN mở cửa" trong phần Cài đặt của cửa trước.'),
    ));
    return;
  }
  String? notice;
  for (;;) {
    if (!context.mounted) return;
    final pin = await requestDevicePin(context, length: operation.devicePinLength!, notice: notice);
    if (pin == null) return;
    final operationId = await devices.updateCapability(device.mac, capability, value, devicePin: pin);
    if (operationId == null) return;
    final outcome = await devices.waitForOperation(device.mac, operationId);
    if (outcome == null) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Đã gửi lệnh mở khóa, cửa chưa phản hồi. Xem lại trạng thái sau ít giây.'),
      ));
      return;
    }
    if (outcome.succeeded) {
      final relock = outcome.relockAfterSeconds;
      messenger.showSnackBar(SnackBar(
        content: Text(relock == null
            ? 'Đã mở khóa cửa.'
            : 'Đã mở khóa cửa. Cửa sẽ tự khóa lại sau $relock giây nếu không mở cửa.'),
      ));
      return;
    }
    if (outcome.reasonCode == 'DEVICE_PIN_INVALID' && (outcome.attemptsRemaining ?? 0) > 0) {
      notice = outcome.failureMessage;
      continue;
    }
    messenger.showSnackBar(SnackBar(content: Text(outcome.failureMessage)));
    return;
  }
}

/// Whether the door has a PIN (null when it has not said).
bool? _pinConfigured(DeviceModel device) {
  for (final capability in device.capabilities) {
    if (capability.capabilityId == 'pin_authentication' && capability.id == 'pin_configured') {
      final value = capability.value;
      return value is bool ? value : null;
    }
  }
  return null;
}

/// Asks for the door PIN; null when cancelled. [notice] says why it is asked
/// again (a wrong PIN and the tries left).
Future<String?> requestDevicePin(
  BuildContext context, {
  required int length,
  String? notice,
}) =>
    showTextPrompt(
      context,
      title: 'Nhập mã PIN của cửa',
      message: 'Mã PIN $length số dùng trên bàn phím cửa. Nhập sai 3 lần, '
          'bàn phím và mở từ xa tạm khóa 30 giây.',
      notice: notice,
      label: 'Mã PIN',
      confirmLabel: 'Mở khóa',
      obscure: true,
      digitsOnly: true,
      maxLength: length,
      validate: (value) => value.length == length ? null : 'Mã PIN gồm $length chữ số',
    );

Future<bool> _confirmOperation(
  BuildContext context,
  CapabilityOperationDescriptor operation,
) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Xác nhận thao tác'),
          content: Text(
            'Bạn có chắc muốn thực hiện “${operation.label.isEmpty ? operation.operationName : operation.label}”?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      ) ??
      false;
}

/// Asks for the account password before a protected operation.
Future<String?> requestOwnerPassword(
  BuildContext context,
  CapabilityOperationDescriptor operation,
) =>
    requestAccountPassword(
      context,
      message:
          'Thao tác “${operation.label.isEmpty ? operation.operationName : operation.label}” cần nhập lại mật khẩu tài khoản.',
    );

/// Asks for the account password; returns it, or null when cancelled.
Future<String?> requestAccountPassword(BuildContext context, {required String message}) => showTextPrompt(
      context,
      title: 'Xác minh chủ sở hữu',
      message: message,
      label: 'Mật khẩu',
      confirmLabel: 'Tiếp tục',
      obscure: true,
    );
