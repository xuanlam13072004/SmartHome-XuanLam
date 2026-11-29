import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A Product's little world on its card, drawn from its state by
/// [ProductSceneView]; its type also picks the card colour ([ProductPalette]).
sealed class ProductScene {
  const ProductScene();

  /// Moves only while the device is doing something.
  bool get animated => false;
}

/// Cửa chính: the house wall with a lit window and the door, ajar when open.
final class DoorScene extends ProductScene {
  const DoorScene({required this.locked, this.openDegrees = 0});

  final bool locked;

  /// 0 when the door is closed.
  final double openDegrees;

  @override
  bool operator ==(Object other) =>
      other is DoorScene && other.locked == locked && other.openDegrees == openDegrees;

  @override
  int get hashCode => Object.hash(locked, openDegrees);
}

/// Mái che: the roof under the sun or the rain; its slats move while it runs.
final class RoofScene extends ProductScene {
  const RoofScene({required this.raining, required this.open, this.moving = false});

  final bool raining;

  /// Open or opening.
  final bool open;
  final bool moving;

  @override
  bool get animated => moving;

  @override
  bool operator ==(Object other) =>
      other is RoofScene && other.raining == raining && other.open == open && other.moving == moving;

  @override
  int get hashCode => Object.hash(raining, open, moving);
}

/// An toàn bếp: a pot with steam; a flame for a fire, gas puffs for a gas
/// alarm.
final class KitchenScene extends ProductScene {
  const KitchenScene({this.fire = false, this.gasAlarm = false});

  final bool fire;
  final bool gasAlarm;

  @override
  bool get animated => fire || gasAlarm;

  @override
  bool operator ==(Object other) =>
      other is KitchenScene && other.fire == fire && other.gasAlarm == gasAlarm;

  @override
  int get hashCode => Object.hash(fire, gasAlarm);
}

/// Tưới cây: plants, the water left in the tank as a band at the bottom, and
/// drops while watering.
final class GardenScene extends ProductScene {
  const GardenScene({this.tankLevel, this.watering = false});

  /// 0–1; null when unknown (no water band).
  final double? tankLevel;
  final bool watering;

  @override
  bool get animated => watering;

  @override
  bool operator ==(Object other) =>
      other is GardenScene && other.tankLevel == tankLevel && other.watering == watering;

  @override
  int get hashCode => Object.hash(tankLevel, watering);
}

/// Camera: the yard in front of the lens, with REC while recording.
final class CameraScene extends ProductScene {
  const CameraScene({this.recording = false});

  final bool recording;

  @override
  bool operator ==(Object other) => other is CameraScene && other.recording == recording;

  @override
  int get hashCode => recording.hashCode;
}

/// The colours of a card: each Product type has its own; red is kept for an
/// alarm and grey for offline.
class ProductPalette {
  const ProductPalette(this.light, this.deep);

  final Color light;
  final Color deep;

  static const door = ProductPalette(Color(0xFF8F97FF), Color(0xFF4A4ED6));
  static const roof = ProductPalette(Color(0xFF66D0FF), Color(0xFF1F7FE0));
  static const kitchen = ProductPalette(Color(0xFFFFC46B), Color(0xFFF06A38));
  static const garden = ProductPalette(Color(0xFF8BDD8C), Color(0xFF279857));
  static const camera = ProductPalette(Color(0xFF94A7B3), Color(0xFF3D505B));
  static const alarm = ProductPalette(Color(0xFFFF7E7E), Color(0xFFC62828));
  static const offline = ProductPalette(Color(0xFFC5CED4), Color(0xFF8D9BA3));

  static ProductPalette of(ProductScene scene) => switch (scene) {
        DoorScene() => door,
        RoofScene() => roof,
        KitchenScene() => kitchen,
        GardenScene() => garden,
        CameraScene() => camera,
      };
}

/// Draws [scene] behind a card's content. The motion runs only while the
/// scene is animated, the card is not dimmed and the system allows motion.
class ProductSceneView extends StatefulWidget {
  const ProductSceneView({
    super.key,
    required this.scene,
    required this.color,
    this.dimmed = false,
  });

  final ProductScene scene;

  /// The card's deep colour: the scene's shapes are drawn in it.
  final Color color;

  /// Offline: grey shapes, no warm light, no motion.
  final bool dimmed;

  @override
  State<ProductSceneView> createState() => _ProductSceneViewState();
}

class _ProductSceneViewState extends State<ProductSceneView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  bool get _moving =>
      widget.scene.animated && !widget.dimmed && !MediaQuery.disableAnimationsOf(context);

  void _sync() {
    if (_moving) {
      if (!_motion.isAnimating) _motion.repeat();
    } else if (_motion.isAnimating) {
      _motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ProductSceneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _ScenePainter(
          scene: widget.scene,
          color: widget.color,
          dimmed: widget.dimmed,
          motion: _motion,
        ),
      ),
    );
  }
}

/// The scenes, drawn in the lower part of the card (the texts are on top).
/// Heights follow the 230 px grid cell; shapes are placed from the left or
/// right edge so wider cards (tablets) keep them in place.
class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.scene,
    required this.color,
    required this.dimmed,
    required this.motion,
  }) : super(repaint: motion);

  final ProductScene scene;
  final Color color;
  final bool dimmed;
  final Animation<double> motion;

  static const Color _warm = Color(0xFFFFE29A);
  static const Color _sun = Color(0xFFFFE08A);
  static const Color _grey = Color(0xFF5F6E77);
  static const Color _greyLight = Color(0xFFB9C2C8);

  /// Rain streaks (x as a share of the width, y in the 230 px cell).
  static const List<Offset> _rain = [
    Offset(0.06, 140), Offset(0.18, 168), Offset(0.27, 146), Offset(0.36, 178),
    Offset(0.45, 152), Offset(0.55, 190), Offset(0.62, 160), Offset(0.71, 182),
    Offset(0.80, 148), Offset(0.90, 172), Offset(0.98, 156), Offset(0.12, 196),
    Offset(0.50, 200), Offset(0.85, 198),
  ];

  /// Plants (x as a share of the width, size).
  static const List<Offset> _plants = [
    Offset(0.13, 1.0), Offset(0.23, 1.3), Offset(0.36, 0.9), Offset(0.56, 1.25),
    Offset(0.69, 0.95), Offset(0.84, 1.15), Offset(0.94, 0.85),
  ];
  static const List<Offset> _sideLeaves = [Offset(0.18, 0.9), Offset(0.46, 1.1), Offset(0.76, 0.9)];

  /// Water drops while watering (x as a share of the width, starting y).
  static const List<Offset> _drops = [
    Offset(0.21, 126), Offset(0.34, 140), Offset(0.48, 122),
    Offset(0.61, 138), Offset(0.75, 126), Offset(0.87, 142),
  ];

  /// Out-of-focus lights in front of the camera: x share, y, radius, opacity.
  static const List<List<double>> _bokeh = [
    [0.10, 128, 16, 0.09], [0.32, 150, 22, 0.06], [0.55, 122, 12, 0.12],
    [0.78, 140, 24, 0.07], [0.92, 172, 14, 0.10], [0.20, 182, 10, 0.12],
    [0.48, 176, 18, 0.06], [0.70, 196, 9, 0.12], [0.05, 205, 20, 0.07],
  ];

  Color get _ink => dimmed ? _grey : color;

  static Paint _fill(Color c, double alpha) => Paint()..color = c.withValues(alpha: alpha);

  @override
  void paint(Canvas canvas, Size size) {
    final t = motion.value;
    switch (scene) {
      case final DoorScene door:
        _door(canvas, size, door);
      case final RoofScene roof:
        _roof(canvas, size, roof, t);
      case final KitchenScene kitchen:
        _kitchen(canvas, size, kitchen, t);
      case final GardenScene garden:
        _garden(canvas, size, garden, t);
      case final CameraScene camera:
        _camera(canvas, size, camera);
    }
  }

  void _door(Canvas canvas, Size size, DoorScene s) {
    final w = size.width;
    final h = size.height;
    double y(double v) => h - 230 + v;
    final ink = _ink;
    final warm = dimmed ? _greyLight : _warm;
    canvas.drawRect(Rect.fromLTRB(0, y(128), w, h), _fill(ink, 0.30));
    canvas.drawPath(
      Path()
        ..moveTo(-10, y(134))
        ..lineTo(w * 0.41, y(100))
        ..lineTo(w * 0.88, y(134)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.20)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
    // The lit window.
    if (!dimmed) canvas.drawCircle(Offset(35, y(164)), 26, _fill(warm, 0.12));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(18, y(150), 34, 28), const Radius.circular(6)),
      _fill(warm, 0.92),
    );
    final bars = Paint()
      ..color = ink.withValues(alpha: 0.45)
      ..strokeWidth = 2.5;
    canvas.drawLine(Offset(35, y(150)), Offset(35, y(178)), bars);
    canvas.drawLine(Offset(18, y(164)), Offset(52, y(164)), bars);
    // The door: light from inside and the leaf turned to the hinge when open.
    final opening = Rect.fromLTWH(w - 72, y(143), 40, 89);
    final open = s.openDegrees > 0;
    if (open && !dimmed) canvas.drawCircle(opening.center, 58, _fill(warm, 0.22));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w - 75, y(140), 46, 92), const Radius.circular(9)),
      _fill(ink, 0.55),
    );
    if (open) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(opening, const Radius.circular(7)),
        _fill(warm, dimmed ? 0.5 : 1),
      );
      final leaf = 6 + 12 * math.sin(math.min(s.openDegrees, 90.0) * math.pi / 180);
      canvas.drawPath(
        Path()
          ..moveTo(opening.left, opening.top)
          ..lineTo(opening.left + leaf, opening.top + 4)
          ..lineTo(opening.left + leaf, opening.bottom - 4)
          ..lineTo(opening.left, opening.bottom)
          ..close(),
        _fill(Colors.white, 0.38),
      );
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(opening, const Radius.circular(7)),
        _fill(Colors.white, 0.22),
      );
      _padlock(canvas, Offset(opening.right - 9, y(190)), s.locked);
    }
  }

  void _padlock(Canvas canvas, Offset c, bool locked) {
    final shackle = Path()
      ..moveTo(c.dx - 4, c.dy - 1)
      ..lineTo(c.dx - 4, c.dy - 5)
      ..arcToPoint(Offset(c.dx + 4, c.dy - 5), radius: const Radius.circular(4))
      ..lineTo(c.dx + 4, locked ? c.dy - 1 : c.dy - 7);
    canvas.drawPath(
      shackle,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(c.dx - 6, c.dy - 1, 12, 9), const Radius.circular(2)),
      Paint()..color = Colors.white,
    );
  }

  void _roof(Canvas canvas, Size size, RoofScene s, double t) {
    final w = size.width;
    final h = size.height;
    double y(double v) => h - 230 + v;
    final ink = _ink;
    if (s.raining) {
      final c = Offset(w - 45, y(122));
      canvas.drawPath(
        Path()
          ..addOval(Rect.fromCircle(center: Offset(c.dx - 12, c.dy), radius: 10))
          ..addOval(Rect.fromCircle(center: Offset(c.dx + 2, c.dy - 5), radius: 13))
          ..addOval(Rect.fromCircle(center: Offset(c.dx + 16, c.dy + 1), radius: 9))
          ..addRRect(RRect.fromRectAndRadius(
            Rect.fromLTRB(c.dx - 20, c.dy, c.dx + 24, c.dy + 10),
            const Radius.circular(5),
          )),
        _fill(Colors.white, 0.55),
      );
      final drop = Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      // The rain falls only while the roof moves; otherwise it is still.
      final fall = s.moving ? t * 22 : 0.0;
      for (final p in _rain) {
        var top = y(p.dy) + fall;
        if (top > y(206)) top -= 66;
        final x = p.dx * w;
        canvas.drawLine(Offset(x, top), Offset(x - 5, top + 11), drop);
      }
    } else {
      final sun = Offset(w - 33, y(120));
      canvas.drawCircle(sun, 34, _fill(_sun, dimmed ? 0.08 : 0.22));
      canvas.drawCircle(sun, 17, _fill(dimmed ? _greyLight : _sun, 1));
      canvas.drawOval(Rect.fromCenter(center: Offset(40, y(150)), width: 52, height: 18), _fill(Colors.white, 0.28));
      canvas.drawOval(Rect.fromCenter(center: Offset(60, y(144)), width: 32, height: 18), _fill(Colors.white, 0.28));
    }
    final post = _fill(ink, 0.55);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(20, y(180), 6, 52), const Radius.circular(2)), post);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w - 29, y(168), 6, 64), const Radius.circular(2)), post);
    // One sloped panel when closed, separate slats when open; while moving,
    // the slats narrow (opening) or widen (closing) in a loop.
    final left = Offset(8, y(182));
    final right = Offset(w - 9, y(166));
    final slope = (right.dy - left.dy) / (right.dx - left.dx);
    const count = 8;
    final step = (right.dx - left.dx) / count;
    final double slat;
    if (s.moving) {
      slat = step * (1 - 0.68 * (s.open ? t : 1 - t));
    } else {
      slat = s.open ? step * 0.32 : step + 0.6;
    }
    final roof = _fill(ink, 0.62);
    for (var k = 0; k < count; k++) {
      final x0 = left.dx + k * step;
      final x1 = math.min(x0 + slat, right.dx);
      final y0 = left.dy + slope * (x0 - left.dx);
      final y1 = left.dy + slope * (x1 - left.dx);
      canvas.drawPath(
        Path()
          ..moveTo(x0, y0)
          ..lineTo(x1, y1)
          ..lineTo(x1, y1 + 9)
          ..lineTo(x0, y0 + 9)
          ..close(),
        roof,
      );
    }
    canvas.drawRect(Rect.fromLTRB(0, y(216), w, h), _fill(ink, 0.35));
  }

  void _kitchen(Canvas canvas, Size size, KitchenScene s, double t) {
    final w = size.width;
    final h = size.height;
    double y(double v) => h - 230 + v;
    final ink = _ink;
    if (s.fire) {
      canvas.drawOval(Rect.fromCenter(center: Offset(40, y(150)), width: 60, height: 24), _fill(const Color(0xFF5A1F1F), 0.25));
      canvas.drawOval(Rect.fromCenter(center: Offset(62, y(140)), width: 40, height: 20), _fill(const Color(0xFF5A1F1F), 0.2));
      final flicker = 1 + 0.05 * math.sin(t * 2 * math.pi);
      canvas.save();
      canvas.translate(w - 59, y(228));
      canvas.scale(flicker, flicker);
      canvas.drawPath(
        Path()
          ..moveTo(0, 0)
          ..relativeCubicTo(-34, -10, -36, -44, -14, -70)
          ..relativeCubicTo(2, 14, 10, 20, 16, 22)
          ..relativeCubicTo(-6, -22, 4, -46, 24, -58)
          ..relativeCubicTo(-4, 22, 10, 32, 16, 48)
          ..relativeCubicTo(8, 22, 0, 50, -42, 58)
          ..close(),
        _fill(const Color(0xFFFFD166), dimmed ? 0.3 : 0.75),
      );
      canvas.drawPath(
        Path()
          ..moveTo(4, 0)
          ..relativeCubicTo(-16, -6, -18, -24, -6, -38)
          ..relativeCubicTo(2, 8, 6, 12, 10, 12)
          ..relativeCubicTo(-2, -12, 2, -24, 12, -30)
          ..relativeCubicTo(-2, 12, 6, 18, 8, 26)
          ..relativeCubicTo(4, 14, -4, 28, -24, 30)
          ..close(),
        _fill(const Color(0xFFFFF3C4), dimmed ? 0.4 : 0.9),
      );
      canvas.restore();
      return;
    }
    canvas.drawRect(Rect.fromLTRB(0, y(198), w, h), _fill(ink, 0.38));
    final pot = _fill(ink, 0.5);
    final left = w - 83;
    canvas.drawPath(
      Path()
        ..moveTo(left, y(172))
        ..relativeLineTo(52, 0)
        ..relativeLineTo(0, 18)
        ..relativeArcToPoint(const Offset(-9, 9), radius: const Radius.circular(9))
        ..relativeLineTo(-34, 0)
        ..relativeArcToPoint(const Offset(-9, -9), radius: const Radius.circular(9))
        ..close(),
      pot,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left - 5, y(167), 62, 7), const Radius.circular(3.5)), pot);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left - 12, y(176), 10, 4), const Radius.circular(2)), pot);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left + 54, y(176), 10, 4), const Radius.circular(2)), pot);
    if (s.gasAlarm) {
      // Gas puffs drifting up.
      final rise = t * 18;
      for (var k = 0; k < 3; k++) {
        final c = Offset(left + 12 + k * 15.0, y(150) - ((rise + k * 6) % 18));
        canvas.drawOval(Rect.fromCenter(center: c, width: 26, height: 16), _fill(const Color(0xFFE5EAD9), 0.55));
      }
      return;
    }
    final steam = Paint()
      ..color = Colors.white.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final x in [left + 12, left + 26, left + 40]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y(160))
          ..relativeCubicTo(-7, -8, 7, -12, 0, -21)
          ..relativeCubicTo(-5, -6, 3, -10, 1, -14),
        steam,
      );
    }
  }

  void _garden(Canvas canvas, Size size, GardenScene s, double t) {
    final w = size.width;
    final h = size.height;
    double y(double v) => h - 230 + v;
    final ink = _ink;
    final leaf = _fill(ink, 0.5);
    for (final p in _plants) {
      final x = p.dx * w;
      final k = p.dy;
      canvas.drawPath(
        Path()
          ..moveTo(x, y(206))
          ..relativeCubicTo(-8 * k, -10 * k, -10 * k, -26 * k, -2 * k, -40 * k)
          ..relativeCubicTo(8 * k, 12 * k, 10 * k, 26 * k, 2 * k, 40 * k)
          ..close(),
        leaf,
      );
    }
    final side = _fill(ink, 0.4);
    for (final p in _sideLeaves) {
      final x = p.dx * w;
      final k = p.dy;
      canvas.drawPath(
        Path()
          ..moveTo(x, y(206))
          ..relativeCubicTo(6 * k, -8 * k, 14 * k, -12 * k, 24 * k, -12 * k)
          ..relativeCubicTo(-4 * k, 9 * k, -12 * k, 13 * k, -24 * k, 12 * k)
          ..close(),
        side,
      );
    }
    final level = s.tankLevel;
    if (level != null) {
      // The water band; its wave moves while watering.
      const length = 43.0;
      final top = y(226 - 34 * level.clamp(0.0, 1.0).toDouble());
      final start = -2 * length + (s.watering ? t * length * 2 : 0.0);
      final wave = Path()..moveTo(start, top);
      var x = start;
      var up = true;
      while (x < w + length) {
        wave.quadraticBezierTo(x + length / 2, top + (up ? -6 : 6), x + length, top);
        x += length;
        up = !up;
      }
      wave
        ..lineTo(x, h)
        ..lineTo(start, h)
        ..close();
      canvas.drawPath(wave, _fill(dimmed ? _greyLight : const Color(0xFF8FDBFA), dimmed ? 0.45 : 0.6));
    }
    if (s.watering && !dimmed) {
      final drop = Paint()..color = Colors.white.withValues(alpha: 0.85);
      for (final d in _drops) {
        final top = y(d.dy) + (t * 24 + d.dx * 50) % 24;
        final x = d.dx * w;
        canvas.drawPath(
          Path()
            ..moveTo(x, top)
            ..relativeCubicTo(-2.6, 3.6, -3.6, 6, 0, 7.4)
            ..relativeCubicTo(3.6, -1.4, 2.6, -3.8, 0, -7.4)
            ..close(),
          drop,
        );
      }
    }
  }

  void _camera(Canvas canvas, Size size, CameraScene s) {
    final w = size.width;
    final h = size.height;
    double y(double v) => h - 230 + v;
    final ink = _ink;
    for (final b in _bokeh) {
      canvas.drawCircle(Offset(b[0] * w, y(b[1])), b[2], _fill(Colors.white, b[3]));
    }
    canvas.drawRect(Rect.fromLTRB(0, y(200), w, h), _fill(ink, 0.45));
    final post = _fill(ink, 0.5);
    for (var x = 8.0; x < w; x += 18) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y(190), 5, 20), const Radius.circular(2)), post);
    }
    final frame = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final corner in [
      [26.0, y(140), 1.0, -1.0],
      [w - 26, y(140), -1.0, -1.0],
      [26.0, y(196), 1.0, 1.0],
      [w - 26, y(196), -1.0, 1.0],
    ]) {
      final cx = corner[0];
      final cy = corner[1];
      canvas.drawPath(
        Path()
          ..moveTo(cx, cy)
          ..relativeLineTo(0, 10 * corner[3])
          ..relativeLineTo(10 * corner[2], 0),
        frame,
      );
    }
    if (s.recording && !dimmed) {
      canvas.drawCircle(Offset(40, y(146)), 4, Paint()..color = const Color(0xFFFF5252));
      final rec = TextPainter(
        text: const TextSpan(
          text: 'REC',
          style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      rec.paint(canvas, Offset(48, y(146) - rec.height / 2));
      rec.dispose();
    }
  }

  @override
  bool shouldRepaint(_ScenePainter oldDelegate) =>
      oldDelegate.scene != scene ||
      oldDelegate.color != color ||
      oldDelegate.dimmed != dimmed ||
      oldDelegate.motion != motion;
}
