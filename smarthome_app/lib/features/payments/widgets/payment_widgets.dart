import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/core.dart';
import '../../../core/utils/time_format.dart';
import '../../../core/widgets/widgets.dart';
import '../data/payment_models.dart';

/// Copies [value] and says so.
void copyPaymentValue(BuildContext context, String label, String value) {
  Clipboard.setData(ClipboardData(text: value));
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã chép $label')));
}

/// The VietQR and the transfer details (account, amount, note), with copy buttons.
/// Shared by the checkout screen and the assistant chat.
class TransferDetails extends StatelessWidget {
  const TransferDetails({super.key, required this.transfer, this.qrSize = 220});

  final PaymentTransfer transfer;
  final double qrSize;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String, bool)>[
      if (transfer.bankName != null) ('Ngân hàng', transfer.bankName!, false),
      ('Số tài khoản', transfer.accountNumber, true),
      if (transfer.accountName != null) ('Chủ tài khoản', transfer.accountName!, false),
      ('Số tiền', formatVnd(transfer.amount), false),
      ('Nội dung', transfer.note, true),
    ];
    return NeuCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Quét mã bằng ứng dụng ngân hàng', style: context.textTheme.titleSmall, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.sm),
          Center(
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.sm)),
              child: QrImageView(data: transfer.qr, size: qrSize, backgroundColor: Colors.white),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final (label, value, copyable) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(width: 100, child: Text(label, style: context.textTheme.bodySmall)),
                  Expanded(
                    child: Text(value, style: context.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  if (copyable)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Chép',
                      icon: const Icon(LucideIcons.copy, size: 16),
                      onPressed: () => copyPaymentValue(context, label.toLowerCase(), value),
                    ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Chuyển khoản thủ công thì nhập đúng nội dung "${transfer.note}" để hệ thống nhận ra.',
            style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// "Tôi đã chuyển khoản": after transferring, the customer says so and staff
/// look for the order code among the bank's incoming money. A dialog first,
/// so a stray tap does not keep the order waiting for staff.
class ReportTransferButton extends StatelessWidget {
  const ReportTransferButton({super.key, required this.order, required this.busy, required this.onReport});

  final PaymentOrder order;
  final bool busy;
  final VoidCallback onReport;

  Future<void> _confirm(BuildContext context) async {
    final amount = order.transfer?.amount ?? (order.amount - order.received);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bạn đã chuyển khoản?'),
        content: Text(
          'Bấm "Đã chuyển" khi bạn đã chuyển ${formatVnd(amount)} với nội dung ${order.code}. '
          'Kế toán sẽ kiểm tra khoản tiền này rồi kích hoạt gói, ứng dụng báo ngay khi xong.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Chưa')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Đã chuyển')),
        ],
      ),
    );
    if (yes == true) onReport();
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: busy ? null : () => _confirm(context),
      icon: const Icon(LucideIcons.badgeCheck, size: 18),
      label: const Text('Tôi đã chuyển khoản'),
    );
  }
}

/// The order is reported as paid: staff are checking. The transfer details
/// stay at hand, folded, in case the money has not left yet.
class ReportedTransfer extends StatelessWidget {
  const ReportedTransfer({super.key, required this.order, this.qrSize = 220});

  final PaymentOrder order;
  final double qrSize;

  @override
  Widget build(BuildContext context) {
    final at = order.reportedAt == null ? '' : ' lúc ${TimeFormat.dateTime(order.reportedAt!)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeuCard(
          child: Row(
            children: [
              Icon(LucideIcons.hourglass, color: context.neu.warningColor),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Bạn đã báo chuyển khoản$at. Kế toán đang kiểm tra khoản tiền có nội dung ${order.code}, '
                  'xong là gói được kích hoạt và ứng dụng báo ngay.',
                  style: context.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
        if (order.transfer != null)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Xem lại thông tin chuyển khoản', style: context.textTheme.bodyMedium),
              children: [TransferDetails(transfer: order.transfer!, qrSize: qrSize)],
            ),
          ),
      ],
    );
  }
}

/// "Mã QR còn hiệu lực 14:59", ticking every second.
class QrCountdown extends StatefulWidget {
  const QrCountdown({super.key, required this.until});

  final DateTime until;

  @override
  State<QrCountdown> createState() => _QrCountdownState();
}

class _QrCountdownState extends State<QrCountdown> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.until.difference(DateTime.now());
    final text = left.isNegative
        ? 'Mã QR đã hết hạn'
        : 'Mã QR còn hiệu lực ${left.inMinutes.toString().padLeft(2, '0')}:${(left.inSeconds % 60).toString().padLeft(2, '0')}';
    return Text(text, textAlign: TextAlign.center, style: context.textTheme.bodyMedium);
  }
}
