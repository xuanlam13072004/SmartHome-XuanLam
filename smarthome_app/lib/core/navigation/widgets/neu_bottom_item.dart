import 'package:flutter/material.dart';
import '../../core.dart';
import '../../widgets/primitives/neu_container.dart';

/// One tab of [NeuBottomBar]: icon, label and, when selected, a short bar under
/// the label. The whole slot takes the tap.
class NeuBottomItem extends StatelessWidget {
  const NeuBottomItem({
    super.key,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.badgeCount = 0,
  });

  /// Red counter on the icon (unread notifications, pending invitations).
  final int badgeCount;
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = isSelected
        ? context.colorScheme.primary
        : context.colorScheme.onSurfaceVariant;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: NeuBottomSlot(
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Badge(
                key: ValueKey<bool>(isSelected),
                isLabelVisible: badgeCount > 0,
                label: Text(badgeCount > 99 ? '99+' : '$badgeCount'),
                child: Icon(icon, color: color, size: NeuBottomSlot.iconSize),
              ),
            ),
            label: label,
            color: color,
            bold: isSelected,
            indicator: isSelected,
          ),
        ),
      ),
    );
  }
}

/// The column every slot of the bar is built from (icon, label, indicator), so
/// the tab labels and the label under the centre button share one line.
class NeuBottomSlot extends StatelessWidget {
  const NeuBottomSlot({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    this.bold = false,
    this.indicator = false,
  });

  static const double iconSize = 24;
  static const Duration _duration = Duration(milliseconds: 200);

  /// [iconSize] tall; the centre slot leaves it empty for the button above.
  final Widget icon;
  final String label;
  final Color color;
  final bool bold;

  /// The short bar under a selected tab's label.
  final bool indicator;

  @override
  Widget build(BuildContext context) {
    final accent = context.colorScheme.primary;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        icon,
        const SizedBox(height: AppSpacing.xs),
        // Narrow phones: a long label shrinks instead of overflowing its slot.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: AnimatedDefaultTextStyle(
            duration: _duration,
            style: context.textTheme.labelSmall!.copyWith(
              color: color,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
            child: Text(label, maxLines: 1, softWrap: false),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        AnimatedOpacity(
          duration: _duration,
          opacity: indicator ? 1.0 : 0.0,
          child: NeuContainer(
            width: 16,
            height: 4,
            borderRadius: AppRadius.full,
            depth: NeuDepth.pressed,
            color: accent.withValues(alpha: 0.2),
            child: Center(
              child: Container(
                width: 8,
                height: 2,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
