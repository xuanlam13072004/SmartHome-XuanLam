import '../../../core/utils/time_format.dart';
import '../../payments/data/payment_models.dart';
import 'assistant_models.dart';

/// What the assistant says in the chat about plans and orders made there.
/// The server writes the replies to messages; these are the app's own lines.
abstract final class ChatTexts {
  static String offerFromList(PlanOffer offer) {
    final prices = offer.prices.map((price) => '${price.months} tháng ${formatVnd(price.amount)}').join(', ');
    final terms = offer.prices.map((price) => '${price.months} tháng').join(' hay ');
    return 'Gói ${offer.planName}: $prices. Bạn muốn mua $terms?';
  }

  static const offerDismissed = 'Được, khi nào cần nâng cấp bạn cứ nhắn mình nhé.';

  static String orderCreated(PaymentOrder order) =>
      'Đây là mã thanh toán gói ${order.planName} ${order.months} tháng. Quét mã QR bằng ứng dụng ngân hàng '
      'để chuyển ${formatVnd(order.amount)} với nội dung ${order.code}. Chuyển xong bạn bấm "Tôi đã chuyển khoản", '
      'mình sẽ báo ngay khi tiền được xác nhận.';

  /// What to say when an order changes; null when nothing worth saying changed.
  static String? orderChanged(PaymentOrder before, PaymentOrder after) {
    if (before.reportedAt == null && after.reported) {
      return 'Mình đã báo kế toán kiểm tra khoản chuyển khoản cho đơn ${after.code}. '
          'Khi tiền được xác nhận, gói sẽ kích hoạt và mình báo bạn ngay.';
    }
    if (before.status == after.status && before.received == after.received) return null;
    switch (after.status) {
      case 'paid':
        final until = after.planExpiresAt == null ? '' : ' đến ${TimeFormat.date(after.planExpiresAt!)}';
        final plan = after.appliedPlanName ?? after.planName;
        if (plan != after.planName) {
          return 'Thanh toán thành công! Mình đã nhận ${formatVnd(after.received)}. Vì bạn đang dùng gói $plan, '
              'số tiền được đổi thành thêm thời gian gói $plan$until.';
        }
        return 'Thanh toán thành công! Mình đã nhận ${formatVnd(after.received)}, gói $plan đã được kích hoạt$until.';
      case 'review':
        return 'Mình mới nhận ${formatVnd(after.received)}, còn thiếu ${formatVnd(after.amount - after.received)}. '
            'Bạn chuyển nốt phần còn lại với cùng nội dung rồi bấm "Tôi đã chuyển khoản" nhé.';
      case 'expired':
        return 'Mã QR của đơn ${after.code} đã hết hạn mà mình chưa nhận được tiền. Nếu bạn đã chuyển khoản đúng '
            'nội dung, bấm "Tôi đã chuyển khoản"; nếu chưa, bấm "Tạo mã mới".';
      case 'cancelled':
        return after.staffNote == null
            ? 'Đã hủy đơn ${after.code}.'
            : 'Kế toán đã hủy đơn ${after.code}. Lý do: ${after.staffNote}';
      default:
        return null;
    }
  }
}
