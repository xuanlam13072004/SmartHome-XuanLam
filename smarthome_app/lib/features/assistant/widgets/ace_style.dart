import 'package:flutter/material.dart';

import '../../../core/core.dart';

/// Colours and shadows of the assistant screen, for light and dark themes.
/// The teal of buttons and of the user's bubbles is deeper than the brand
/// teal so that white text on it reads (5.3:1).
abstract final class AceStyle {
  /// Buttons and filled controls with white text or icons.
  static const Color button = Color(0xFF00796B);

  /// The user's bubbles.
  static const LinearGradient user = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF00806F), Color(0xFF006E62)],
  );

  /// Teal text and outlines on the page and on Ace's bubbles.
  static Color ink(BuildContext context) => context.isDark ? const Color(0xFF5FDCD2) : const Color(0xFF00695E);

  /// Ace's bubbles and the input field.
  static Color bubble(BuildContext context) => context.isDark ? const Color(0xFF272B36) : const Color(0xFFF9FAFC);

  /// A command card or a draft inside Ace's bubble.
  static Color well(BuildContext context) => context.isDark ? const Color(0xFF1E2028) : const Color(0xFFEEF0F5);

  /// The soft lift of a bubble or the input field.
  static List<BoxShadow> lift(BuildContext context) => [
        BoxShadow(
          color: context.isDark ? const Color(0x59000000) : const Color(0x2E788498),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];

  /// A raised card on the page (light from the top left), as elsewhere in the app.
  static List<BoxShadow> raised(BuildContext context) => context.isDark
      ? const [
          BoxShadow(color: Color(0x66000000), offset: Offset(6, 6), blurRadius: 14),
          BoxShadow(color: Color(0x8C343846), offset: Offset(-5, -5), blurRadius: 12),
        ]
      : const [
          BoxShadow(color: Color(0x8CA8B0BE), offset: Offset(6, 6), blurRadius: 14),
          BoxShadow(color: Color(0xE6FFFFFF), offset: Offset(-6, -6), blurRadius: 14),
        ];

  /// An icon in its own colour on a light tint of it.
  static ({Color icon, Color tint}) hue(BuildContext context, Color color) => context.isDark
      ? (icon: Color.lerp(color, Colors.white, 0.45)!, tint: color.withValues(alpha: 0.22))
      : (icon: color, tint: color.withValues(alpha: 0.13));
}

/// Three dots that rise one after another (Ace thinking, a voice being read).
/// Still when the system asks for less motion.
class AceDots extends StatefulWidget {
  const AceDots({super.key, required this.color, this.size = 6});

  final Color color;
  final double size;

  @override
  State<AceDots> createState() => _AceDotsState();
}

class _AceDotsState extends State<AceDots> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _motion,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var dot = 0; dot < 3; dot++)
              Padding(
                padding: EdgeInsets.only(left: dot == 0 ? 0 : widget.size * 0.66),
                child: _dot(dot),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dot(int index) {
    // Each dot rises over a third of the cycle, one after another.
    final phase = (_motion.value - index * 0.125) % 1;
    final rise = phase < 0.35 ? (1 - (phase / 0.175 - 1).abs()) : 0.0;
    return Transform.translate(
      offset: Offset(0, -widget.size * 0.66 * rise),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.color.withValues(alpha: 0.35 + 0.65 * rise),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
