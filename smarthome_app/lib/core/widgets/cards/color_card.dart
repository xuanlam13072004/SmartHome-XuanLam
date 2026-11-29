import 'package:flutter/material.dart';

import '../../core.dart';

/// A device card painted in its own colour (Tổng quan, a room): a gradient
/// with a soft light sheen and a coloured shadow, an optional [background]
/// (a Product's scene) behind the content, a slow red pulse around the card
/// during an alarm, faded back when offline. It sinks a little while pressed.
/// Its size comes from the parent (a grid cell).
class ColorCard extends StatefulWidget {
  const ColorCard({
    super.key,
    required this.light,
    required this.deep,
    required this.child,
    this.background,
    this.alarm = false,
    this.dimmed = false,
    this.onTap,
    this.semanticLabel,
  });

  /// Top-left and bottom-right colours of the gradient.
  final Color light;
  final Color deep;
  final Widget child;

  /// Drawn over the gradient, under the content.
  final Widget? background;

  /// A danger to see now: a red ring that pulses slowly.
  final bool alarm;

  /// Offline: the card fades back.
  final bool dimmed;
  final VoidCallback? onTap;

  /// Read instead of the card's texts (when nothing inside is interactive).
  final String? semanticLabel;

  static const double radius = 26;

  /// A card colour as shown in the current theme: a little deeper in dark
  /// mode so it does not glare.
  static Color shade(BuildContext context, Color color) =>
      context.isDark ? Color.lerp(color, Colors.black, 0.18)! : color;

  /// A soft shade under the white texts: they read on the light end of a
  /// gradient (yellow, light green) and over a scene.
  static const List<Shadow> _textShadows = [
    Shadow(color: Color(0x47000000), offset: Offset(0, 1), blurRadius: 5),
  ];

  /// The small capitals above the name (the Product type).
  static TextStyle? eyebrowStyle(BuildContext context) =>
      context.textTheme.labelSmall?.copyWith(
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.9,
        color: Colors.white.withValues(alpha: 0.94),
        shadows: _textShadows,
      );

  /// The device name.
  static TextStyle? nameStyle(BuildContext context) =>
      context.textTheme.titleMedium?.copyWith(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        height: 1.22,
        color: Colors.white,
        shadows: _textShadows,
      );

  @override
  State<ColorCard> createState() => _ColorCardState();
}

class _ColorCardState extends State<ColorCard>
    with SingleTickerProviderStateMixin {
  static const BorderRadius _radius =
      BorderRadius.all(Radius.circular(ColorCard.radius));
  static const Color _alarmRing = Color(0xFFE53935);

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _pressed = false;

  bool get _pulsing =>
      widget.alarm && !MediaQuery.disableAnimationsOf(context);

  void _syncPulse() {
    if (_pulsing) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else if (_pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(ColorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _press(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final light = ColorCard.shade(context, widget.light);
    final deep = ColorCard.shade(context, widget.deep);
    final shadow = context.isDark
        ? Colors.black.withValues(alpha: 0.35)
        : deep.withValues(alpha: 0.38);
    final alarm = widget.alarm;
    final pulsing = _pulsing;
    final tappable = widget.onTap != null;
    final background = widget.background;

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: _radius,
        gradient: LinearGradient(
          begin: const Alignment(-0.6, -1),
          end: const Alignment(0.6, 1),
          colors: [light, deep],
        ),
        boxShadow: [
          BoxShadow(color: shadow, offset: const Offset(0, 10), blurRadius: 20),
        ],
      ),
      child: ClipRRect(
        borderRadius: _radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (background != null) background,
            // Light on the top-left corner, like glass.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)],
                  stops: [0.0, 0.38],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              // Fixed grid cells: large system fonts grow the text, but no
              // more than a cell holds.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: widget.child,
              ),
            ),
          ],
        ),
      ),
    );

    final labelled = widget.semanticLabel != null;
    return Semantics(
      button: tappable,
      label: widget.semanticLabel,
      // The label replaces the texts and with them the tap of the gesture
      // detector below, so the card carries the tap itself.
      onTap: labelled ? widget.onTap : null,
      excludeSemantics: labelled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: tappable ? (_) => _press(true) : null,
        onTapUp: tappable ? (_) => _press(false) : null,
        onTapCancel: tappable ? () => _press(false) : null,
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 250),
            opacity: widget.dimmed ? 0.7 : 1.0,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final t = Curves.easeInOut.transform(_pulse.value);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: _radius,
                    boxShadow: [
                      if (alarm)
                        BoxShadow(
                          color: _alarmRing.withValues(
                            alpha: pulsing ? 0.45 - 0.25 * t : 0.35,
                          ),
                          spreadRadius: pulsing ? 2 + 5 * t : 3,
                        ),
                    ],
                  ),
                  child: child,
                );
              },
              child: card,
            ),
          ),
        ),
      ),
    );
  }
}

/// White round chip with the device's icon in the card's colour.
class ColorCardIcon extends StatelessWidget {
  const ColorCardIcon({super.key, required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: Color(0x29000000), offset: Offset(0, 6), blurRadius: 12),
        ],
      ),
      child: Icon(icon, size: 22, color: color),
    );
  }
}

/// The state as a white pill with text in [color], a little deeper so it
/// reads on white; [live] adds a dot (the device is doing something now, or
/// an alarm).
class ColorCardStatus extends StatelessWidget {
  const ColorCardStatus({
    super.key,
    required this.label,
    required this.color,
    this.live = false,
  });

  final String label;
  final Color color;
  final bool live;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (live) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(
                color: Color.lerp(color, Colors.black, 0.25),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Up to two short facts at the bottom of a card, as dark glass pills with
/// white text. The second shows only when both fit side by side, so a narrow
/// card (a small phone) shows one whole fact rather than two cut ones.
class ColorCardFacts extends StatelessWidget {
  const ColorCardFacts({super.key, required this.facts});

  final List<String> facts;

  static const double _gap = 4;
  static const EdgeInsets _padding = EdgeInsets.symmetric(horizontal: 7, vertical: 5);

  @override
  Widget build(BuildContext context) {
    if (facts.isEmpty) return const SizedBox.shrink();
    final style = context.textTheme.labelSmall?.copyWith(
      color: Colors.white,
      fontWeight: FontWeight.w700,
    );
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // One pixel to spare for rounding.
        final both = facts.length > 1 &&
            _width(facts[0], style, scaler) + _gap + _width(facts[1], style, scaler) <=
                constraints.maxWidth - 1;
        return Row(
          children: [
            Flexible(child: _pill(facts[0], style)),
            if (both) ...[
              const SizedBox(width: _gap),
              _pill(facts[1], style),
            ],
          ],
        );
      },
    );
  }

  static Widget _pill(String fact, TextStyle? style) => Container(
        padding: _padding,
        decoration: BoxDecoration(
          color: const Color(0x66101228),
          borderRadius: BorderRadius.circular(AppRadius.full),
        ),
        child: Text(fact, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      );

  /// The width of a pill holding [fact].
  static double _width(String fact, TextStyle? style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: fact, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width + _padding.horizontal;
    painter.dispose();
    return width;
  }
}
