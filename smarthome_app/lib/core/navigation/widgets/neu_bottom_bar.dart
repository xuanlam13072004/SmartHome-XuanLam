import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core.dart';
import 'neu_bottom_item.dart';

/// The tab bar: two tabs on each side and, between them, a round button on a
/// rise shaped like Mount Fuji. The bar's top edge climbs from a gentle foot up
/// steep flanks to a flat summit, where the button sits in a hollow with a
/// soft teal glow.
///
/// Only the bar's shape takes touches: beside the rise, the screen under it
/// (which scrolls behind the bar, `Scaffold.extendBody`) stays tappable.
class NeuBottomBar extends StatefulWidget {
  const NeuBottomBar({
    super.key,
    required this.items,
    required this.centerIcon,
    required this.centerLabel,
    required this.onCenterTap,
    this.centerChild,
  });

  /// The four tabs, left to right ([NeuBottomItem]); two go on each side.
  final List<Widget> items;

  /// The button on the summit and the word under it.
  final IconData centerIcon;
  final String centerLabel;
  final VoidCallback onCenterTap;

  /// Drawn on the button instead of [centerIcon] (Ace's eyes).
  final Widget? centerChild;

  /// The bar under the rise.
  static const double barHeight = 68;

  /// How far the summit rises above the bar's top edge.
  static const double riseHeight = 33;

  @override
  State<NeuBottomBar> createState() => _NeuBottomBarState();
}

class _NeuBottomBarState extends State<NeuBottomBar> {
  /// Tablets and landscape: the bar keeps a phone's width, centred.
  static const double _maxWidth = 560;

  /// Room between the two pairs of tabs (less on very narrow phones).
  static const double _centerGap = 102;

  /// Touch area of the centre button, larger than the button itself.
  static const double _hitSize = 68;

  /// A second tap while the screen is still opening is ignored.
  static const Duration _tapGuard = Duration(milliseconds: 800);

  bool _pressed = false;
  DateTime? _openedAt;

  void _press(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  void _open() {
    _press(false);
    final now = DateTime.now();
    final last = _openedAt;
    if (last != null && now.difference(last) < _tapGuard) return;
    _openedAt = now;
    widget.onCenterTap();
  }

  /// The button and the word under it answer the same way.
  Widget _centerTap(Widget child) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapCancel: () => _press(false),
        onTap: _open,
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    assert(widget.items.length == 4, 'NeuBottomBar takes four tabs, two on each side');
    final neu = context.neu;
    final dark = context.isDark;
    final scheme = context.colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.md,
        // Above the home indicator / gesture bar.
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.sm,
      ),
      // Large system font sizes: the labels grow, but no more than the bar holds.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final summit = _FujiShape.summit(width);
                return SizedBox(
                  width: width,
                  height: NeuBottomBar.riseHeight + NeuBottomBar.barHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _FujiBarPainter(
                              width: width,
                              // Dark mode: a shade lighter than the page so the
                              // bar stands out; light mode: the page colour.
                              surface: dark ? scheme.surfaceContainerHigh : neu.surface,
                              shadowDark: neu.shadowDark,
                              shadowLight: neu.shadowLight,
                              glow: AppPalette.primaryTeal,
                              dark: dark,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: AppSpacing.xs,
                        right: AppSpacing.xs,
                        bottom: 0,
                        height: NeuBottomBar.barHeight,
                        child: Row(
                          children: [
                            Expanded(child: widget.items[0]),
                            Expanded(child: widget.items[1]),
                            SizedBox(
                              width: math.min(_centerGap, width * 0.29),
                              // Screen readers get the button above; this is
                              // only the word under it.
                              child: ExcludeSemantics(
                                child: _centerTap(
                                  NeuBottomSlot(
                                    icon: const SizedBox(height: NeuBottomSlot.iconSize),
                                    label: widget.centerLabel,
                                    color: scheme.primary,
                                    bold: true,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(child: widget.items[2]),
                            Expanded(child: widget.items[3]),
                          ],
                        ),
                      ),
                      Positioned(
                        left: summit.dx - _hitSize / 2,
                        top: summit.dy - _hitSize / 2,
                        width: _hitSize,
                        height: _hitSize,
                        child: Semantics(
                          button: true,
                          label: widget.centerLabel,
                          child: _centerTap(
                            Center(
                              child: _CenterButton(
                                icon: widget.centerIcon,
                                pressed: _pressed,
                                child: widget.centerChild,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The round button on the summit: brand teal, lighter at the top left, with
/// a soft shadow; it sinks a little while pressed.
class _CenterButton extends StatelessWidget {
  const _CenterButton({required this.icon, required this.pressed, this.child});

  final IconData icon;
  final bool pressed;
  final Widget? child;

  /// Lighter and deeper tints of the brand teal.
  static const Color _tealTop = Color(0xFF5FDCD2);
  static const Color _tealBottom = Color(0xFF00897E);

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: pressed ? 0.92 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: Container(
        width: _FujiShape.buttonSize,
        height: _FujiShape.buttonSize,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_tealTop, AppPalette.primaryTeal, _tealBottom],
            stops: [0.0, 0.55, 1.0],
          ),
          boxShadow: [
            BoxShadow(
              color: Color(0x73008C80),
              offset: Offset(0, 5),
              blurRadius: 6,
            ),
          ],
        ),
        child: Center(child: child ?? Icon(icon, color: Colors.white, size: 26)),
      ),
    );
  }
}

/// The outline and the summit's measurements, from the approved sketch (a
/// 358 px wide bar whose top edge is 33 px below the summit).
abstract final class _FujiShape {
  static const double cornerRadius = 28;

  /// The button's centre sits this far below the bar's top edge.
  static const double buttonDrop = 2;
  static const double buttonSize = 56;
  static const double wellRadius = 32;
  static const double glowRadius = 46;

  static Offset summit(double width) =>
      Offset(width / 2, NeuBottomBar.riseHeight + buttonDrop);

  /// y = 0 is the summit, y = [NeuBottomBar.riseHeight] the bar's top edge.
  static Path outline(double width) {
    const top = NeuBottomBar.riseHeight;
    const bottom = top + NeuBottomBar.barHeight;
    const peak = top - NeuBottomBar.riseHeight;
    const r = cornerRadius;
    const corner = Radius.circular(r);
    final cx = width / 2;
    return Path()
      ..moveTo(r, top)
      // Left foot, flank and flat summit; the right side mirrors them.
      ..lineTo(cx - 84, top)
      ..cubicTo(cx - 53, top, cx - 36, top - 12, cx - 29, top - 25)
      ..quadraticBezierTo(cx - 25, peak, cx - 17, peak)
      ..lineTo(cx + 17, peak)
      ..quadraticBezierTo(cx + 25, peak, cx + 29, top - 25)
      ..cubicTo(cx + 36, top - 12, cx + 53, top, cx + 84, top)
      ..lineTo(width - r, top)
      ..arcToPoint(Offset(width, top + r), radius: corner)
      ..lineTo(width, bottom - r)
      ..arcToPoint(Offset(width - r, bottom), radius: corner)
      ..lineTo(r, bottom)
      ..arcToPoint(const Offset(0, bottom - r), radius: corner)
      ..lineTo(0, top + r)
      ..arcToPoint(const Offset(r, top), radius: corner)
      ..close();
  }
}

/// Paints the bar (the same raised shadows as the cards, following the rise),
/// a light rim, the glow and the hollow under the button.
class _FujiBarPainter extends CustomPainter {
  _FujiBarPainter({
    required this.width,
    required this.surface,
    required this.shadowDark,
    required this.shadowLight,
    required this.glow,
    required this.dark,
  }) : _outline = _FujiShape.outline(width);

  final double width;
  final Color surface;
  final Color shadowDark;
  final Color shadowLight;
  final Color glow;
  final bool dark;
  final Path _outline;

  @override
  void paint(Canvas canvas, Size size) {
    final shadows = AppShadows.raisedStrong(
      darkShadow: shadowDark,
      lightShadow: shadowLight,
    ).shadows;
    for (final shadow in shadows) {
      canvas.drawPath(_outline.shift(shadow.offset), shadow.toPaint());
    }
    canvas.drawPath(_outline, Paint()..color = surface);
    canvas.drawPath(
      _outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: dark ? 0.06 : 1.0),
    );

    final summit = _FujiShape.summit(width);
    canvas.drawCircle(
      summit,
      _FujiShape.glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glow.withValues(alpha: dark ? 0.38 : 0.45),
            glow.withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromCircle(center: summit, radius: _FujiShape.glowRadius),
        ),
    );
    // The hollow: darker towards the top, like a groove lit from above.
    canvas.drawCircle(
      summit,
      _FujiShape.wellRadius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.16),
          radius: 0.6,
          colors: dark
              ? const [Color(0xFF191B22), Color(0xFF2B2E3A)]
              : const [Color(0xFFDDE1E9), Color(0xFFF7F8FB)],
          stops: const [0.72, 1.0],
        ).createShader(
          Rect.fromCircle(center: summit, radius: _FujiShape.wellRadius),
        ),
    );
  }

  /// Touches count only inside the outline.
  @override
  bool? hitTest(Offset position) => _outline.contains(position);

  @override
  bool shouldRepaint(_FujiBarPainter oldDelegate) =>
      oldDelegate.width != width ||
      oldDelegate.surface != surface ||
      oldDelegate.shadowDark != shadowDark ||
      oldDelegate.shadowLight != shadowLight ||
      oldDelegate.glow != glow ||
      oldDelegate.dark != dark;
}
