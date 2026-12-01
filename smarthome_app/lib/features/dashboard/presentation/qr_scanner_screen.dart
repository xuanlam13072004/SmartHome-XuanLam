import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/core.dart';
import '../models/device_qr_payload.dart';
import 'add_device_sheet.dart';

class QRScannerScreen extends StatefulWidget {
  const QRScannerScreen({super.key, this.controller});

  /// The camera; tests pass one that does not start. The screen disposes it.
  final MobileScannerController? controller;

  @override
  State<QRScannerScreen> createState() => _QRScannerScreenState();
}

class _QRScannerScreenState extends State<QRScannerScreen> {
  late final MobileScannerController _scannerController = widget.controller ?? MobileScannerController();
  bool _isProcessing = false;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isProcessing) return;

    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;

    final barcode = barcodes.first;
    if (barcode.rawValue != null) {
      _processQRData(barcode.rawValue!);
    }
  }

  void _processQRData(String rawData) {
    setState(() => _isProcessing = true);

    try {
      final payload = DeviceQrPayload.parse(rawData);
      _scannerController.stop();
      // Mở Form xác nhận
      _openConfirmationSheet(payload.mac, payload.secretKey);
      return;
    } catch (e) {
      // Ignored: JSON parse error
    }

    // Nếu mã sai định dạng, hiển thị lỗi và cho phép quét lại
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Đây không phải mã QR của thiết bị'),
        backgroundColor: context.colorScheme.error,
        duration: const Duration(seconds: 2),
      ),
    );

    // Đợi 2s rồi cho quét tiếp
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _isProcessing = false);
    });
  }

  void _openConfirmationSheet(String mac, String secret) {
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AddDeviceSheet(
        initialMac: mac,
        initialSecret: secret,
      ),
    ).then((claimed) {
      if (!mounted) return;
      if (claimed == true) {
        Navigator.of(context).pop(true);
        return;
      }
      _scannerController.start();
      setState(() => _isProcessing = false);
    });
  }

  /// Mã ghép nối là nội dung của tem QR. Khi không quét được (máy không có
  /// camera, tem đang hiện trên chính màn hình này), người dùng sao chép mã
  /// rồi dán vào đây.
  Future<void> _openPasteCode() async {
    setState(() => _isProcessing = true);
    _scannerController.stop();
    final payload = await showDialog<DeviceQrPayload>(
      context: context,
      builder: (context) => const _PasteCodeDialog(),
    );
    if (!mounted) return;
    if (payload == null) {
      _scannerController.start();
      setState(() => _isProcessing = false);
      return;
    }
    _openConfirmationSheet(payload.mac, payload.secretKey);
  }

  void _openManualEntry() {
    _scannerController.stop();
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const AddDeviceSheet(),
    ).then((claimed) {
      if (!mounted) return;
      if (claimed == true) {
        Navigator.of(context).pop(true);
        return;
      }
      _scannerController.start();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, box) {
          // The frame is centred; the hint sits just above it and the buttons
          // at the bottom, so they never cover each other (even at 320 px).
          final cutOut = box.maxWidth * 0.7;
          final cutOutTop = (box.maxHeight - cutOut) / 2;
          return Stack(
            children: [
              // Camera
              MobileScanner(
                controller: _scannerController,
                onDetect: _onDetect,
                errorBuilder: (context, error, child) => const ColoredBox(color: Colors.black),
              ),

              ValueListenableBuilder<MobileScannerState>(
                valueListenable: _scannerController,
                builder: (context, camera, _) {
                  final problem = camera.error;
                  if (problem != null) {
                    return Center(
                      child: _CameraProblem(
                        error: problem,
                        onRetry: problem.errorCode == MobileScannerErrorCode.unsupported
                            ? null
                            : () => _scannerController.start(),
                      ),
                    );
                  }
                  return Stack(
                    children: [
                      // Overlay làm mờ
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: QROverlayShape(
                              borderColor: context.colorScheme.primary,
                              borderRadius: 12,
                              borderLength: 40,
                              borderWidth: 8,
                              cutOutSize: cutOut,
                              overlayColor: Colors.black54,
                            ),
                          ),
                        ),
                      ),
                      // Hướng dẫn, ngay trên khung quét
                      Positioned(
                        left: AppSpacing.lg,
                        right: AppSpacing.lg,
                        bottom: box.maxHeight - cutOutTop + AppSpacing.lg,
                        child: Text(
                          'Hướng camera vào mã QR\ntrên thiết bị để kết nối',
                          textAlign: TextAlign.center,
                          style: context.textTheme.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                            shadows: const [Shadow(color: Colors.black87, blurRadius: 4)],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),

              // Nút Back & Flash
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Quay lại',
                        icon: const Icon(Icons.arrow_back, color: Colors.white, size: 28),
                        onPressed: () => context.pop(),
                      ),
                      ValueListenableBuilder<MobileScannerState>(
                        valueListenable: _scannerController,
                        builder: (context, camera, _) {
                          if (!camera.isRunning || camera.torchState == TorchState.unavailable) {
                            return const SizedBox.shrink();
                          }
                          final on = camera.torchState == TorchState.on;
                          return IconButton(
                            tooltip: on ? 'Tắt đèn' : 'Bật đèn',
                            icon: Icon(
                              on ? LucideIcons.flashlight : LucideIcons.flashlightOff,
                              color: on ? Colors.yellow : Colors.white,
                              size: 28,
                            ),
                            onPressed: () => _scannerController.toggleTorch(),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // Nhập thủ công hoặc dán mã ghép nối
              Positioned(
                left: AppSpacing.md,
                right: AppSpacing.md,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: AppSpacing.lg),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      TextButton.icon(
                        onPressed: _openManualEntry,
                        icon: const Icon(LucideIcons.keyboard, color: Colors.white),
                        label: const Text(
                          'Nhập mã thủ công',
                          style: TextStyle(color: Colors.white, fontSize: 16),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _openPasteCode,
                        icon: const Icon(LucideIcons.clipboard, color: Colors.white),
                        label: const Text(
                          'Dán mã ghép nối',
                          style: TextStyle(color: Colors.white, fontSize: 16),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The camera cannot be used: why, in the user's words, and what to do
/// instead (the buttons below still work).
class _CameraProblem extends StatelessWidget {
  const _CameraProblem({required this.error, this.onRetry});

  final MobileScannerException error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final (title, message) = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied => (
          'Ace chưa được dùng camera',
          'Hãy cho phép Ace dùng camera trong phần Cài đặt của điện thoại rồi bấm Thử lại. '
              'Bạn cũng có thể nhập hoặc dán mã ghép nối ở bên dưới.',
        ),
      MobileScannerErrorCode.unsupported => (
          'Máy này không có camera để quét',
          'Hãy nhập hoặc dán mã ghép nối ở bên dưới.',
        ),
      _ => (
          'Chưa mở được camera',
          'Hãy thử lại, hoặc nhập hay dán mã ghép nối ở bên dưới.',
        ),
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 80, AppSpacing.xl, 140),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(LucideIcons.cameraOff, color: Colors.white, size: 32),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: context.textTheme.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.textTheme.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.85), height: 1.4),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(LucideIcons.refreshCw, size: 18),
              label: const Text('Thử lại'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white70),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hộp thoại dán nội dung tem QR (mã ghép nối) đã sao chép.
class _PasteCodeDialog extends StatefulWidget {
  const _PasteCodeDialog();

  @override
  State<_PasteCodeDialog> createState() => _PasteCodeDialogState();
}

class _PasteCodeDialogState extends State<_PasteCodeDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted) return;
      if (text.isEmpty) {
        setState(() => _error = 'Bộ nhớ tạm đang trống');
        return;
      }
      _controller.text = text;
      setState(() => _error = null);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Chưa đọc được bộ nhớ tạm. Hãy dán thẳng vào ô.');
    }
  }

  void _submit() {
    try {
      Navigator.of(context).pop(DeviceQrPayload.parse(_controller.text.trim()));
    } catch (_) {
      setState(() => _error = 'Đây không phải mã ghép nối của thiết bị. Hãy sao chép lại mã trên tem.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Dán mã ghép nối'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Mã ghép nối là nội dung của tem QR trên thiết bị. '
              'Sao chép mã đó rồi dán vào ô dưới đây.',
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _controller,
              autofocus: true,
              minLines: 3,
              maxLines: 5,
              keyboardType: TextInputType.multiline,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: 'Dán mã ghép nối vào đây',
                errorText: _error,
                errorMaxLines: 2,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: 'Dán từ bộ nhớ tạm',
                  icon: const Icon(LucideIcons.clipboard),
                  onPressed: _pasteFromClipboard,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Tiếp tục'),
        ),
      ],
    );
  }
}

/// Custom Shape cho khung ngắm QR
class QROverlayShape extends ShapeBorder {
  const QROverlayShape({
    this.borderColor = Colors.red,
    this.borderWidth = 3.0,
    this.overlayColor = const Color.fromRGBO(0, 0, 0, 80),
    this.borderRadius = 0,
    this.borderLength = 40,
    this.cutOutSize = 250,
  });

  final Color borderColor;
  final double borderWidth;
  final Color overlayColor;
  final double borderRadius;
  final double borderLength;
  final double cutOutSize;

  @override
  EdgeInsetsGeometry get dimensions => const EdgeInsets.all(10);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) {
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(getOuterPath(rect), Offset.zero);
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    Path path = Path();
    path.addRect(rect);

    double cutoutX = (rect.width - cutOutSize) / 2;
    double cutoutY = (rect.height - cutOutSize) / 2;

    path.addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cutoutX, cutoutY, cutOutSize, cutOutSize),
        Radius.circular(borderRadius),
      ),
    );

    return path;
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final width = rect.width;
    final borderWidthSize = width / 2;
    final borderLengthSize = borderLength > cutOutSize / 2 + borderWidthSize
        ? borderWidthSize / 2
        : borderLength;

    double cutoutX = (rect.width - cutOutSize) / 2;
    double cutoutY = (rect.height - cutOutSize) / 2;

    final paint = Paint()
      ..color = overlayColor
      ..style = PaintingStyle.fill;

    // Draw background
    canvas.drawPath(getOuterPath(rect), paint);

    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth;

    // Vẽ 4 góc
    final path = Path();
    // Góc trên trái
    path.moveTo(cutoutX, cutoutY + borderLengthSize);
    path.lineTo(cutoutX, cutoutY + borderRadius);
    path.quadraticBezierTo(cutoutX, cutoutY, cutoutX + borderRadius, cutoutY);
    path.lineTo(cutoutX + borderLengthSize, cutoutY);

    // Góc trên phải
    path.moveTo(cutoutX + cutOutSize - borderLengthSize, cutoutY);
    path.lineTo(cutoutX + cutOutSize - borderRadius, cutoutY);
    path.quadraticBezierTo(cutoutX + cutOutSize, cutoutY, cutoutX + cutOutSize,
        cutoutY + borderRadius);
    path.lineTo(cutoutX + cutOutSize, cutoutY + borderLengthSize);

    // Góc dưới trái
    path.moveTo(cutoutX, cutoutY + cutOutSize - borderLengthSize);
    path.lineTo(cutoutX, cutoutY + cutOutSize - borderRadius);
    path.quadraticBezierTo(cutoutX, cutoutY + cutOutSize,
        cutoutX + borderRadius, cutoutY + cutOutSize);
    path.lineTo(cutoutX + borderLengthSize, cutoutY + cutOutSize);

    // Góc dưới phải
    path.moveTo(cutoutX + cutOutSize - borderLengthSize, cutoutY + cutOutSize);
    path.lineTo(cutoutX + cutOutSize - borderRadius, cutoutY + cutOutSize);
    path.quadraticBezierTo(cutoutX + cutOutSize, cutoutY + cutOutSize,
        cutoutX + cutOutSize, cutoutY + cutOutSize - borderRadius);
    path.lineTo(cutoutX + cutOutSize, cutoutY + cutOutSize - borderLengthSize);

    canvas.drawPath(path, borderPaint);
  }

  @override
  ShapeBorder scale(double t) {
    return QROverlayShape(
      borderColor: borderColor,
      borderWidth: borderWidth * t,
      overlayColor: overlayColor,
      borderRadius: borderRadius * t,
      borderLength: borderLength * t,
      cutOutSize: cutOutSize * t,
    );
  }
}
