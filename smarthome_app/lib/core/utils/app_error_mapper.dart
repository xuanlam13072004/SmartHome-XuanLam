import 'package:dio/dio.dart';

/// Maps backend error responses to user-friendly Vietnamese messages.
///
/// The user never sees a code or an English sentence: a code this app does
/// not know shows the server's own message when it is Vietnamese (voice,
/// assistant, payments, push), else a sentence chosen by the HTTP status,
/// else [generic].
class AppErrorMapper {
  /// What is shown when nothing more precise can be said.
  static const String generic = 'Đã xảy ra lỗi. Vui lòng thử lại';

  /// What a device reason code nobody translated says.
  static const String genericReason = 'Không thực hiện được';

  static final RegExp _vietnamese = RegExp(
    '[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]',
    caseSensitive: false,
  );

  /// Written for the user (Vietnamese), not for developers.
  static bool _forUser(String? message) => message != null && _vietnamese.hasMatch(message);

  static String mapError(dynamic error) {
    if (error is DioException) {
      return _mapDioError(error);
    }
    if (error is Exception) {
      return _cleanExceptionMessage(error.toString());
    }
    return generic;
  }

  static String _mapDioError(DioException error) {
    // Try to extract backend error message
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      final backendError = data['error'];
      String? errorCode;
      String? message;

      if (backendError is Map) {
        errorCode = backendError['code']?.toString();
        message = backendError['message']?.toString();
      } else if (backendError is String) {
        errorCode = backendError;
      }
      message ??= data['message']?.toString();

      final known = errorCode == null ? null : _messages[errorCode];
      if (known != null) return known;
      // Voice, assistant, payments and push answer in Vietnamese for the user.
      if (_forUser(message)) return message!;
    }

    // Fallback based on HTTP status
    switch (error.response?.statusCode) {
      case 400:
        return 'Dữ liệu không hợp lệ';
      case 401:
        return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại';
      case 403:
        return 'Bạn không có quyền thực hiện thao tác này';
      case 404:
        return 'Không tìm thấy nội dung yêu cầu';
      case 409:
        return 'Dữ liệu bị trùng lặp';
      case 500:
        return 'Lỗi máy chủ. Vui lòng thử lại sau';
      case 502:
      case 503:
        return 'Máy chủ tạm thời không khả dụng';
      default:
        break;
    }

    // Fallback based on DioException type
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Kết nối quá thời gian. Kiểm tra mạng và thử lại';
      case DioExceptionType.connectionError:
        return 'Không thể kết nối tới máy chủ';
      case DioExceptionType.cancel:
        return 'Yêu cầu đã bị huỷ';
      case DioExceptionType.badResponse:
        return generic;
      default:
        return 'Lỗi kết nối. Vui lòng thử lại';
    }
  }

  /// The backend error code of a failed request (`error.code`), if any.
  static String? codeOf(Object? error) {
    if (error is! DioException) return null;
    final data = error.response?.data;
    if (data is! Map) return null;
    final backendError = data['error'];
    if (backendError is Map) return backendError['code']?.toString();
    if (backendError is String) return backendError;
    return null;
  }

  /// Vietnamese for a backend or device reason code; [genericReason] for a
  /// code this app does not know.
  static String messageForCode(String errorCode) => _messages[errorCode] ?? genericReason;

  /// Known backend and device codes, in Vietnamese for the user.
  static const Map<String, String> _messages = {
    'ACCOUNT_EXISTS': 'Tài khoản đã tồn tại',
    'EMAIL_EXISTS': 'Email đã được sử dụng',
    'CONFLICT': 'Dữ liệu đã tồn tại hoặc đang được sử dụng',
    'VALIDATION_ERROR': 'Dữ liệu không hợp lệ',
    'FST_ERR_RATE_LIMIT': 'Bạn thao tác quá nhanh. Vui lòng thử lại sau',
    'INVALID_CREDENTIALS': 'Email hoặc mật khẩu không đúng',
    'ACCOUNT_LOCKED': 'Tài khoản đã bị khóa. Vui lòng liên hệ hỗ trợ.',
    'SESSION_NOT_FOUND': 'Phiên đăng nhập không hợp lệ',
    'INVALID_SESSION': 'Phiên đăng nhập không hợp lệ',
    'INVALID_REFRESH_TOKEN': 'Phiên đăng nhập không hợp lệ. Vui lòng đăng nhập lại',
    'TOKEN_EXPIRED': 'Phiên đăng nhập đã hết hạn',
    'TOKEN_INVALID': 'Phiên đăng nhập không hợp lệ. Vui lòng đăng nhập lại',
    'DEVICE_NOT_FOUND': 'Không tìm thấy thiết bị',
    'DEVICE_NOT_AUTHENTIC': 'Không xác minh được thiết bị. Hãy quét lại mã QR trên thiết bị',
    'INVALID_DEVICE_SECRET': 'Mã ghép nối không đúng. Hãy quét lại mã QR trên thiết bị',
    'DEVICE_ALREADY_CLAIMED': 'Thiết bị đã được liên kết với tài khoản khác',
    'INVALID_DEVICE_PRODUCT': 'Sản phẩm của thiết bị không được hỗ trợ',
    'INVALID_DEVICE_NAME': 'Tên thiết bị không hợp lệ',
    'NOT_DEVICE_OWNER': 'Bạn không phải chủ sở hữu thiết bị này',
    'DEVICE_OFFLINE': 'Thiết bị đang ngoại tuyến',
    'INVALID_DEVICE_PRODUCT_REVISION': 'Phiên bản thiết bị này chưa được hỗ trợ',
    'PRODUCT_REVISION_UNAVAILABLE': 'Phiên bản thiết bị này tạm thời chưa dùng được',
    'OPERATION_NOT_SUPPORTED': 'Thiết bị không hỗ trợ thao tác này',
    'OPERATION_FORBIDDEN': 'Bạn không có quyền thực hiện thao tác này',
    'OPERATION_INPUT_INVALID': 'Dữ liệu thao tác không hợp lệ',
    'RESOURCE_NOT_SUPPORTED': 'Thiết bị không hỗ trợ tính năng này',
    'RESOURCE_FORBIDDEN': 'Bạn không có quyền dùng tính năng này của thiết bị',
    'RESOURCE_SESSION_REQUIRED': 'Không mở được. Hãy mở lại từ trang thiết bị',
    'RESOURCE_SESSION_NOT_FOUND': 'Phiên xem đã hết hạn. Hãy mở lại',
    'RESOURCE_OPERATION_UNAVAILABLE': 'Thiết bị chưa hỗ trợ tính năng này',
    'CREDENTIAL_FORBIDDEN':
        'Chỉ chủ sở hữu thiết bị mới được quản lý thông tin bảo mật',
    'CREDENTIAL_NOT_SUPPORTED':
        'Thiết bị không hỗ trợ loại thông tin bảo mật này',
    'CREDENTIAL_MATERIAL_INVALID':
        'Thông tin bảo mật không đúng định dạng yêu cầu',
    'CREDENTIAL_KEY_UNAVAILABLE':
        'Thiết bị chưa sẵn sàng nhận thông tin bảo mật',
    'REAUTHENTICATION_REQUIRED': 'Thao tác này cần xác minh lại mật khẩu',
    'STATE_VERSION_CONFLICT':
        'Trạng thái thiết bị đã thay đổi. Vui lòng thử lại',
    'DEVICE_FORBIDDEN': 'Bạn không có quyền truy cập thiết bị này',
    'CAMERA_UNAVAILABLE': 'Camera chưa có nguồn hình',
    'CAMERA_OFFLINE': 'Camera đang ngoại tuyến',
    'RECORDING_UNAVAILABLE': 'Không có bản ghi trong khoảng thời gian này',
    'RESOURCE_SESSION_LIMIT':
        'Đã đủ số người xem cùng lúc. Vui lòng thử lại sau',
    'RESOURCE_SESSION_INACTIVE': 'Phiên xem đã kết thúc',
    'MEDIA_RELAY_NOT_CONFIGURED': 'Hệ thống chưa bật tính năng xem camera',
    'MEDIA_INGEST_UNAVAILABLE': 'Camera chưa kết nối được máy chủ video',
    'MEDIA_INGEST_FAILED': 'Camera chưa kết nối được máy chủ video',
    'MEDIA_INGEST_FORBIDDEN': 'Máy chủ video từ chối camera',
    'DEVICE_OPERATION_REJECTED': 'Thiết bị từ chối thao tác',
    // Door PIN (opening a door from the app; the door checks the PIN)
    'DEVICE_PIN_REQUIRED': 'Cần nhập mã PIN của cửa',
    'DEVICE_PIN_FORMAT_INVALID': 'Mã PIN không đúng định dạng',
    'DEVICE_PIN_INVALID': 'Sai mã PIN',
    'DEVICE_PIN_LOCKED_OUT': 'Nhập sai quá nhiều lần, mã PIN đang tạm khóa',
    'DEVICE_PIN_NOT_SET': 'Cửa chưa có mã PIN. Hãy đặt mã PIN trong phần Cài đặt của cửa',
    'DEVICE_PIN_PROOF_INVALID': 'Cửa không đọc được mã PIN đã gửi. Vui lòng thử lại',
    'UNSAFE_DOOR_POSITION': 'Cửa chưa đóng hẳn hoặc cảm biến cửa lỗi nên chưa khóa được',
    'ACTUATOR_BUSY': 'Thiết bị đang thực hiện lệnh khác, thử lại sau ít giây',
    'ACTUATOR_TIMEOUT': 'Khóa không chuyển kịp, hãy kiểm tra cửa',
    // Why a device refused (the same codes from the firmware and the simulator)
    'RAIN_PROTECTION_ACTIVE':
        'Đang mưa và mái ở chế độ tự động nên không mở được. Chuyển sang thủ công nếu vẫn muốn mở',
    'ACTIVE_HAZARD': 'Đang có sự cố nên không thử còi được',
    'SIREN_MUTED': 'Còi đang tạm tắt nên không thử được',
    'INVALID_DURATION': 'Thời gian không hợp lệ',
    'HAZARD_NOT_CLEARED': 'Nguy cơ vẫn còn nên chưa kết thúc sự cố được',
    'HAZARD_STILL_ACTIVE': 'Nguy cơ vẫn còn nên chưa kết thúc sự cố được',
    'INCIDENT_NOT_ACTIVE': 'Không có sự cố nào đang mở',
    'INCIDENT_ID_MISMATCH': 'Sự cố đã thay đổi. Vui lòng tải lại',
    'SENSOR_FAULT': 'Cảm biến đang lỗi nên chưa làm được',
    'IRRIGATION_CYCLE_ACTIVE': 'Đang có lượt tưới khác',
    'PUMP_COOLDOWN': 'Bơm đang nghỉ giữa hai lượt tưới, thử lại sau ít phút',
    'LOW_WATER': 'Bể sắp hết nước nên không tưới được',
    'RESERVOIR_SENSOR_FAULT': 'Không đọc được mực nước bể nên không tưới được',
    'INVALID_INPUT': 'Dữ liệu thao tác không hợp lệ',
    // Account center
    'RATE_LIMITED': 'Bạn thao tác quá nhanh. Vui lòng thử lại sau',
    'ACCOUNT_NOT_FOUND': 'Không tìm thấy tài khoản',
    'ACCESS_TOKEN_REVOKED': 'Phiên đăng nhập đã kết thúc. Vui lòng đăng nhập lại',
    'INVALID_ACCESS_TOKEN': 'Phiên đăng nhập không hợp lệ. Vui lòng đăng nhập lại',
    'INVALID_PASSWORD': 'Mật khẩu không đúng',
    'PASSWORD_UNCHANGED': 'Mật khẩu mới phải khác mật khẩu hiện tại',
    'PASSWORD_CHANGED_CONCURRENTLY':
        'Mật khẩu vừa được đổi ở nơi khác. Vui lòng thử lại',
    'ACCOUNT_OWNS_DEVICES':
        'Bạn cần gỡ hết thiết bị mình sở hữu trước khi xóa tài khoản',
    // Rooms
    'ROOM_NAME_TAKEN': 'Bạn đã có phòng với tên này',
    'ROOM_LIMIT_REACHED': 'Bạn đã tạo đủ số phòng tối đa',
    'ROOM_NOT_FOUND': 'Phòng không còn tồn tại',
    'ROOM_ORDER_MISMATCH': 'Danh sách phòng vừa thay đổi. Vui lòng tải lại',
    // Scenes
    'SCENE_NOT_FOUND': 'Kịch bản không còn tồn tại',
    'SCENE_NAME_TAKEN': 'Bạn đã có kịch bản với tên này',
    'SCENE_LIMIT_REACHED': 'Bạn đã tạo đủ số kịch bản tối đa',
    'SCENE_TOO_MANY_STEPS': 'Kịch bản có quá nhiều bước',
    'SCENE_EMPTY': 'Kịch bản chưa có bước nào',
    'SCENE_ALREADY_RUNNING': 'Kịch bản này đang chạy',
    'SCENE_ACTION_NOT_ALLOWED': 'Thao tác này không dùng được trong kịch bản',
    'SCENE_ACTION_NEEDS_PIN': 'Mở khóa cửa cần nhập mã PIN mỗi lần nên không đặt vào kịch bản được',
    'SCENE_ORDER_MISMATCH': 'Danh sách kịch bản vừa thay đổi. Vui lòng tải lại',
    'SCENE_RUN_NOT_FOUND': 'Không tìm thấy lần chạy này',
    'SCENE_STEP_FAILED': 'Không gửi được lệnh tới thiết bị',
    'SCENE_SCHEDULE_DUPLICATE': 'Kịch bản đã có lịch vào giờ và ngày này',
    'SCENE_SCHEDULE_LIMIT': 'Kịch bản đã có đủ số lịch tối đa',
    'SCENE_SCHEDULE_NOT_FOUND': 'Lịch hẹn giờ không còn tồn tại',
    'SCENE_PROTECTED_STEPS': 'Kịch bản có thao tác cần mật khẩu nên không thể chạy tự động',
    'SCENE_HAS_SCHEDULES': 'Hãy tắt hẹn giờ của kịch bản trước khi thêm thao tác cần mật khẩu',
    'SCENE_USED_BY_AUTOMATION': 'Kịch bản đang được tự động hóa dùng nên không thể thêm thao tác cần mật khẩu',
    'AUTOMATION_NAME_TAKEN': 'Đã có tự động hóa trùng tên',
    'AUTOMATION_LIMIT': 'Bạn đã tạo đủ số tự động hóa tối đa',
    'AUTOMATION_NOT_FOUND': 'Tự động hóa không còn tồn tại',
    'AUTOMATION_TRIGGER_INVALID': 'Điều kiện kích hoạt không còn dùng được, hãy chọn lại',
    'AUTOMATION_CONDITION_INVALID': 'Có điều kiện không còn dùng được, hãy chọn lại',
    'WEATHER_LOCATION_REQUIRED': 'Hãy đặt vị trí nhà (Cá nhân → Vị trí nhà & thời tiết) trước khi dùng điều kiện thời tiết',
    'WEATHER_LOCATION_OUTSIDE': 'Vị trí nhà phải ở Việt Nam',
    'WEATHER_PROVINCE_UNKNOWN': 'Không có tỉnh/thành phố này',
    'WEATHER_UNAVAILABLE': 'Máy chủ chưa bật tính năng thời tiết',
    'SUGGESTION_ALREADY_ADDED': 'Gợi ý này đã được thêm',
    'SUGGESTION_NOT_FOUND': 'Gợi ý không còn phù hợp với thiết bị của bạn',
    'INVALID_TIMEZONE': 'Múi giờ không hợp lệ',
    'INVALID_CURSOR': 'Danh sách đã thay đổi. Vui lòng tải lại',
    'INVALID_EVENT_CURSOR': 'Danh sách đã thay đổi. Vui lòng tải lại',
    'WEATHER_AREA_UNKNOWN': 'Không tìm thấy khu vực này',
    // Sharing a device
    'ALREADY_MEMBER': 'Người này đã có quyền dùng thiết bị',
    'CANNOT_INVITE_SELF': 'Bạn là chủ thiết bị này nên không cần tự mời mình',
    'INVITE_ALREADY_PENDING': 'Đã có lời mời đang chờ người này trả lời',
    'INVITE_EXPIRED': 'Lời mời đã hết hạn. Hãy nhờ chủ thiết bị mời lại',
    'INVITE_NOT_FOUND': 'Lời mời không còn tồn tại',
    'INVITE_NOT_PENDING': 'Lời mời này đã được trả lời hoặc đã bị hủy',
    'MEMBER_LIMIT_REACHED': 'Thiết bị đã được chia sẻ cho đủ số người tối đa',
    'MEMBER_NOT_FOUND': 'Người này không còn trong danh sách chia sẻ',
    'OWNER_CANNOT_LEAVE': 'Chủ thiết bị không rời thiết bị được. Hãy gỡ thiết bị nếu không dùng nữa',
    'PERMISSION_NOT_SHAREABLE': 'Có quyền không chia sẻ được cho người khác',
    'ACCESS_REVOKED': 'Bạn không còn quyền dùng thiết bị này',
    'DEVICE_EVENT_HISTORY_FORBIDDEN': 'Bạn không có quyền xem lịch sử của thiết bị này',
    'OPERATION_NOT_FOUND': 'Không tìm thấy thao tác này',
    'CREDENTIAL_TIMEOUT': 'Thiết bị không phản hồi kịp khi nhận thông tin bảo mật',
    'FST_REQ_FILE_TOO_LARGE': 'Tệp gửi lên quá lớn',
    'INTERNAL_ERROR': 'Lỗi máy chủ. Vui lòng thử lại sau',
    // Reasons a device operation ended without success
    'DEVICE_REMOVED': 'Thiết bị đã bị gỡ',
    'OPERATION_TIMEOUT': 'Thiết bị không phản hồi kịp',
    'OPERATION_TIMED_OUT': 'Thiết bị không phản hồi kịp',
    'OPERATION_REJECTED': 'Thiết bị từ chối thao tác',
    'OPERATION_FAILED': 'Thiết bị báo lỗi khi thực hiện',
    'OPERATION_CANCELLED': 'Thao tác đã bị hủy',
  };

  /// An exception's own text only when it was written for the user in
  /// Vietnamese; "FormatException: …" and the like never show.
  static String _cleanExceptionMessage(String message) {
    message = message.replaceFirst(RegExp(r'^Exception:\s*'), '');
    message = message.replaceFirst(RegExp(r'^Error:\s*'), '');
    if (message.length > 160 || !_forUser(message)) return generic;
    return message;
  }
}
