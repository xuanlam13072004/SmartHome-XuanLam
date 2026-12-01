import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/core.dart';
import '../../../core/utils/app_error_mapper.dart';
import '../../../core/widgets/widgets.dart';
import '../providers/devices_provider.dart';
import '../../rooms/presentation/room_picker_sheet.dart';
import '../../rooms/providers/rooms_providers.dart';
import '../../rooms/room_icons.dart';

/// What the server accepts when a device is added (api-gateway claimSchema).
abstract final class DeviceClaimRules {
  static final RegExp code = RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$');
  static const int secretMin = 8;
  static const int secretMax = 128;
  static const int nameMax = 120;

  /// Why the form cannot be sent yet, in the user's words (null: it can).
  static String? problem({required String code, required String secret}) {
    if (code.isEmpty || secret.isEmpty) return 'Hãy nhập mã thiết bị và mã bảo mật in trên tem';
    if (!DeviceClaimRules.code.hasMatch(code)) {
      return 'Mã thiết bị chưa đúng. Mã gồm 6 cặp chữ số hoặc chữ A–F, ví dụ AA:BB:CC:DD:EE:FF';
    }
    if (secret.length < secretMin || secret.length > secretMax) {
      return 'Mã bảo mật chưa đúng. Hãy nhập lại đúng như in trên tem';
    }
    return null;
  }
}

class AddDeviceSheet extends ConsumerStatefulWidget {
  const AddDeviceSheet({
    super.key,
    this.initialMac,
    this.initialSecret,
  });

  final String? initialMac;
  final String? initialSecret;

  @override
  ConsumerState<AddDeviceSheet> createState() => _AddDeviceSheetState();
}

class _AddDeviceSheetState extends ConsumerState<AddDeviceSheet> {
  late final TextEditingController _macController;
  late final TextEditingController _secretKeyController;
  final _nameController = TextEditingController();

  bool _isLoading = false;
  String? _errorMsg;
  /// Room to put the new device in; null = decide later.
  String? _roomId;

  @override
  void initState() {
    super.initState();
    _macController = TextEditingController(text: widget.initialMac);
    _secretKeyController = TextEditingController(text: widget.initialSecret);
  }

  @override
  void dispose() {
    _macController.dispose();
    _secretKeyController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final mac = _macController.text.trim().toUpperCase();
    final secret = _secretKeyController.text.trim();
    final name = _nameController.text.trim();

    final problem = DeviceClaimRules.problem(code: mac, secret: secret);
    if (problem != null) {
      setState(() => _errorMsg = problem);
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final placed = await ref.read(devicesProvider.notifier).claimDevice(
            mac,
            secret,
            name: name.isNotEmpty ? name : null,
            roomId: _roomId,
          );

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      context.pop(true);
      if (!placed) {
        messenger.showSnackBar(const SnackBar(
          content: Text('Đã thêm thiết bị nhưng chưa xếp được vào phòng. Bạn có thể chọn phòng trong trang thiết bị.'),
        ));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = AppErrorMapper.mapError(e);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Để bottom sheet bo viền và tránh bị che bởi keyboard
    return Container(
      decoration: BoxDecoration(
        color: context.colorScheme.surface,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.lg,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: AppSpacing.xl),
                decoration: BoxDecoration(
                  color: context.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
              ),
            ),
            Row(
              children: [
                Icon(LucideIcons.plugZap,
                    color: context.colorScheme.primary, size: 28),
                const SizedBox(width: AppSpacing.md),
                Text(
                  'Thêm thiết bị mới',
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            _buildTextField(
              context: context,
              controller: _macController,
              label: 'Mã thiết bị',
              hintText: 'VD: AA:BB:CC:DD:EE:FF (in trên tem)',
              prefixIcon: LucideIcons.cpu,
              readOnly: widget.initialMac != null,
              maxLength: 17,
            ),
            const SizedBox(height: AppSpacing.md),
            _buildTextField(
              context: context,
              controller: _secretKeyController,
              label: 'Mã bảo mật',
              hintText: 'Mã in trên tem của thiết bị',
              prefixIcon: LucideIcons.key,
              obscureText: true,
              readOnly: widget.initialSecret != null,
              maxLength: DeviceClaimRules.secretMax,
            ),
            const SizedBox(height: AppSpacing.md),
            _buildTextField(
              context: context,
              controller: _nameController,
              label: 'Tên thiết bị (Tùy chọn)',
              hintText: 'VD: Cửa cổng chính',
              prefixIcon: LucideIcons.type,
              maxLength: DeviceClaimRules.nameMax,
            ),
            const SizedBox(height: AppSpacing.md),
            _buildRoomField(context),
            if (_errorMsg != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                _errorMsg!,
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colorScheme.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            SizedBox(
              width: double.infinity,
              child: NeuButton(
                onPressed: _isLoading ? () {} : _submit,
                child: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Kết nối'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomField(BuildContext context) {
    final room = ref.watch(roomsProvider).valueOrNull?.byId(_roomId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Phòng (Tùy chọn)',
          style: context.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppSpacing.xs),
        InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: _isLoading
              ? null
              : () async {
                  final choice = await pickRoom(
                    context,
                    currentRoomId: room?.id,
                    title: 'Đặt thiết bị vào phòng',
                  );
                  if (choice != null && mounted) setState(() => _roomId = choice.roomId);
                },
          child: InputDecorator(
            decoration: InputDecoration(
              prefixIcon: Icon(
                room == null ? unassignedRoomIcon : roomIcon(room.icon),
                color: context.colorScheme.primary,
              ),
              suffixIcon: const Icon(Icons.chevron_right_rounded),
              filled: true,
              fillColor: context.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide.none,
              ),
            ),
            child: Text(room?.name ?? 'Chưa xếp phòng'),
          ),
        ),
      ],
    );
  }

  Widget _buildTextField({
    required BuildContext context,
    required TextEditingController controller,
    required String label,
    required String hintText,
    required IconData prefixIcon,
    bool obscureText = false,
    bool readOnly = false,
    int? maxLength,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: context.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: readOnly ? context.colorScheme.onSurfaceVariant : null,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextField(
          controller: controller,
          obscureText: obscureText,
          readOnly: readOnly,
          // A quiet limit (no counter) at what the server accepts.
          inputFormatters: [if (maxLength != null) LengthLimitingTextInputFormatter(maxLength)],
          style: TextStyle(
            color: readOnly ? context.colorScheme.onSurfaceVariant : null,
          ),
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: Icon(prefixIcon, color: context.colorScheme.primary),
            filled: true,
            fillColor: context.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.3),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide:
                  BorderSide(color: context.colorScheme.primary, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
