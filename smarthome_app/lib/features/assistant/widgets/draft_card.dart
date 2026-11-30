import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../scenes/scene_icons.dart';
import '../data/assistant_models.dart';
import '../providers/assistant_chat.dart';
import 'ace_style.dart';

/// A scene or automation the assistant drafted, under its message: its icon
/// and name, what starts it, the steps, and "Lưu" / "Thôi". Nothing exists
/// until "Lưu"; once saved, "Mở" opens it in the Kịch bản editor.
class DraftCard extends StatelessWidget {
  const DraftCard({
    super.key,
    required this.draft,
    required this.state,
    required this.onSave,
    required this.onDismiss,
    required this.onOpen,
  });

  final AssistantDraft draft;
  final DraftState state;
  final VoidCallback onSave;
  final VoidCallback onDismiss;

  /// Null until saved.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final ink = AceStyle.ink(context);
    final muted = context.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final hue = AceStyle.hue(context, const Color(0xFF4A4ED6));
    Widget line(IconData icon, String text, {bool strong = false}) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 16, color: ink),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: strong
                      ? context.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500)
                      : context.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        );
    return DecoratedBox(
      decoration: BoxDecoration(color: AceStyle.well(context), borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.smMd + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: hue.tint, borderRadius: BorderRadius.circular(12)),
                  child: Icon(sceneIcon(draft.icon), size: 19, color: hue.icon),
                ),
                const SizedBox(width: AppSpacing.smMd - 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(draft.automation ? 'Tự động hóa' : 'Kịch bản chạy bằng tay', style: muted),
                      Text(draft.name, style: context.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
            if (draft.trigger != null) line(LucideIcons.clock, draft.trigger!, strong: true),
            for (final condition in draft.conditions) line(LucideIcons.filter, condition),
            if (draft.window != null) line(LucideIcons.clock3, draft.window!),
            for (final step in draft.steps)
              line(LucideIcons.chevronRight, step.delay == null ? step.label : '${step.label} · ${step.delay}'),
            if (draft.notify != null) line(LucideIcons.bell, 'Gửi thông báo: "${draft.notify}"'),
            const SizedBox(height: AppSpacing.smMd),
            switch (state) {
              DraftState.open => Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    FilledButton.icon(
                      onPressed: onSave,
                      style: FilledButton.styleFrom(
                        backgroundColor: AceStyle.button,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(LucideIcons.check, size: 16),
                      label: Text(draft.automation ? 'Lưu và bật' : 'Lưu kịch bản'),
                    ),
                    TextButton(
                      onPressed: onDismiss,
                      style: TextButton.styleFrom(foregroundColor: scheme.onSurface, shape: const StadiumBorder()),
                      child: const Text('Thôi'),
                    ),
                  ],
                ),
              DraftState.saving => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: ink)),
                    const SizedBox(width: AppSpacing.sm),
                    Text('Đang lưu…', style: muted),
                  ],
                ),
              DraftState.saved => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.checkCircle2, size: 16, color: context.neu.successColor),
                    const SizedBox(width: AppSpacing.xs),
                    Text('Đã lưu', style: muted),
                    if (onOpen != null)
                      TextButton(
                        onPressed: onOpen,
                        style: TextButton.styleFrom(foregroundColor: ink),
                        child: const Text('Mở'),
                      ),
                  ],
                ),
              DraftState.dismissed => Text('Đã bỏ qua', style: muted),
            },
          ],
        ),
      ),
    );
  }
}
