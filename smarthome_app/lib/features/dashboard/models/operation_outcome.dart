import '../../../core/utils/app_error_mapper.dart';

/// How a device operation ended (GET /devices/:mac/operations/:id): what the
/// device itself answered, not just that the command was sent.
class DeviceOperationOutcome {
  const DeviceOperationOutcome({
    required this.status,
    this.reasonCode,
    this.result = const {},
  });

  /// succeeded · rejected · failed · timed_out · cancelled
  final String status;
  final String? reasonCode;

  /// Bounded details from the device (attempts left, lockout, relock).
  final Map<String, dynamic> result;

  static const terminalStatuses = {'succeeded', 'rejected', 'failed', 'timed_out', 'cancelled'};

  bool get succeeded => status == 'succeeded';

  int? _seconds(String key) {
    final value = result[key];
    return value is num && value >= 0 ? value.toInt() : null;
  }

  /// Wrong door PIN: how many tries are left before the lockout.
  int? get attemptsRemaining => _seconds('attempts_remaining');
  int? get lockoutSeconds => _seconds('lockout_seconds');

  /// After a remote unlock: the door locks itself again unless it is opened.
  int? get relockAfterSeconds => _seconds('relock_after_seconds');

  /// Why it did not happen, in Vietnamese.
  String get failureMessage {
    final code = reasonCode;
    if (code == 'DEVICE_PIN_INVALID') {
      final lockout = lockoutSeconds;
      if (lockout != null && lockout > 0) {
        return 'Sai mã PIN. Bàn phím và mở từ xa tạm khóa $lockout giây.';
      }
      final left = attemptsRemaining;
      return left == null ? 'Sai mã PIN' : 'Sai mã PIN, còn $left lần thử';
    }
    if (code == 'DEVICE_PIN_LOCKED_OUT') {
      final lockout = lockoutSeconds;
      return lockout == null
          ? 'Nhập sai quá nhiều lần, mã PIN đang tạm khóa'
          : 'Nhập sai quá nhiều lần, thử lại sau $lockout giây';
    }
    if (code != null && code.isNotEmpty) return AppErrorMapper.messageForCode(code);
    return switch (status) {
      'timed_out' => AppErrorMapper.messageForCode('OPERATION_TIMED_OUT'),
      'cancelled' => AppErrorMapper.messageForCode('OPERATION_CANCELLED'),
      'failed' => AppErrorMapper.messageForCode('OPERATION_FAILED'),
      _ => AppErrorMapper.messageForCode('OPERATION_REJECTED'),
    };
  }

  factory DeviceOperationOutcome.fromJson(Map<String, dynamic> json) => DeviceOperationOutcome(
        status: json['status']?.toString() ?? '',
        reasonCode: json['reason_code']?.toString(),
        result: json['result'] is Map ? Map<String, dynamic>.from(json['result'] as Map) : const {},
      );
}
