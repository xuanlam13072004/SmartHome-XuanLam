import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// What Ace is doing, shown by its orb.
enum AceMood { idle, listening, thinking, speaking, happy, sorry }

/// Where Ace's eyes are while someone types beside it (sign-in screens).
enum AceGaze {
  /// As the mood shows.
  ahead,

  /// At the field below, where the user is typing.
  down,

  /// Shut, so as not to see a password being typed.
  closed,

  /// One eye open: the password is shown.
  peeking,
}

/// Ace, the assistant: a sphere of light in the app's teal with two eyes.
/// It breathes and blinks when ready, swells with the voice while listening,
/// glances up while its light turns when thinking, pulses with each word it
/// reads aloud, smiles when something is done and droops when it could not
/// be. Beside a form it looks at the field being filled, shuts its eyes
/// while a password is typed and peeks with one eye when it is shown. Drawn
/// still when the system asks for less motion or [animate] is false. Screen
/// readers skip it: the texts beside it say the same.
class AceOrb extends StatefulWidget {
  const AceOrb({
    super.key,
    this.size = 128,
    this.mood = AceMood.idle,
    this.gaze = AceGaze.ahead,
    this.animate = true,
    this.level,
    this.beat,
  });

  /// Diameter of the sphere; its glow and the listening rings reach beyond.
  final double size;
  final AceMood mood;
  final AceGaze gaze;

  /// False: drawn still (the avatar of an older message).
  final bool animate;

  /// Loudness of the microphone (0..1) while listening.
  final Stream<double>? level;

  /// Notifies on each word read aloud.
  final Listenable? beat;

  @override
  State<AceOrb> createState() => _AceOrbState();
}

/// The parts of a mood, blended when the mood changes.
@immutable
class _Pose {
  const _Pose({
    this.lookX = 0,
    this.lookY = 0,
    this.eyeHeight = 1,
    this.droop = 0,
    this.smile = 0,
    this.colour = 1,
    this.swirl = 0,
    this.listen = 0,
    this.talk = 0,
    this.green = 0,
    this.glow = 1,
    this.shutLeft = 0,
    this.shutRight = 0,
  });

  factory _Pose.of(AceMood mood, AceGaze gaze) {
    final pose = switch (mood) {
      AceMood.idle => const _Pose(),
      AceMood.listening => const _Pose(eyeHeight: 1.12, listen: 1),
      AceMood.thinking => const _Pose(lookX: 0.2, lookY: -0.07, swirl: 1),
      AceMood.speaking => const _Pose(talk: 1),
      AceMood.happy => const _Pose(smile: 1, green: 1),
      AceMood.sorry => const _Pose(lookY: 0.075, eyeHeight: 0.62, droop: 1, colour: 0.4, glow: 0.35),
    };
    return switch (gaze) {
      AceGaze.ahead => pose,
      AceGaze.down => pose._watching(lookX: -0.16, lookY: 0.075),
      AceGaze.closed => pose._watching(shutLeft: 1, shutRight: 1),
      AceGaze.peeking => pose._watching(lookX: -0.16, lookY: 0.075, shutLeft: 1),
    };
  }

  /// This pose with the eyes moved or shut.
  _Pose _watching({double lookX = 0, double lookY = 0, double shutLeft = 0, double shutRight = 0}) => _Pose(
        lookX: this.lookX + lookX,
        lookY: this.lookY + lookY,
        eyeHeight: eyeHeight,
        droop: droop,
        smile: smile,
        colour: colour,
        swirl: swirl,
        listen: listen,
        talk: talk,
        green: green,
        glow: glow,
        shutLeft: shutLeft,
        shutRight: shutRight,
      );

  /// Where the eyes look, in radii from their place.
  final double lookX;
  final double lookY;
  final double eyeHeight;

  /// 1: the left (right) eye is shut, a thin line.
  final double shutLeft;
  final double shutRight;

  /// 1: the eyes slant down at the outer corners.
  final double droop;

  /// 1: the eyes are closed in a smile.
  final double smile;

  /// Saturation of the sphere (1: full colour).
  final double colour;

  /// The thinking sheen and the turning light.
  final double swirl;
  final double listen;
  final double talk;

  /// The glow turns from teal to green.
  final double green;
  final double glow;

  static _Pose lerp(_Pose a, _Pose b, double t) {
    double mix(double from, double to) => from + (to - from) * t;
    return _Pose(
      lookX: mix(a.lookX, b.lookX),
      lookY: mix(a.lookY, b.lookY),
      eyeHeight: mix(a.eyeHeight, b.eyeHeight),
      droop: mix(a.droop, b.droop),
      smile: mix(a.smile, b.smile),
      colour: mix(a.colour, b.colour),
      swirl: mix(a.swirl, b.swirl),
      listen: mix(a.listen, b.listen),
      talk: mix(a.talk, b.talk),
      green: mix(a.green, b.green),
      glow: mix(a.glow, b.glow),
      shutLeft: mix(a.shutLeft, b.shutLeft),
      shutRight: mix(a.shutRight, b.shutRight),
    );
  }
}

/// What the painter draws now; it repaints when this changes.
class _OrbFrame extends ChangeNotifier {
  /// Seconds since the orb started moving.
  double time = 0;

  /// Angle of the thinking sheen.
  double spin = 0;

  /// Smoothed microphone loudness.
  double level = 0;

  /// 1 on a spoken word, fading.
  double pulse = 0;
  _Pose pose = const _Pose();

  void changed() => notifyListeners();
}

class _AceOrbState extends State<AceOrb> with SingleTickerProviderStateMixin {
  final _OrbFrame _frame = _OrbFrame();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  _Pose _from = const _Pose();
  _Pose _to = const _Pose();
  double _blend = 1;
  double _targetLevel = 0;
  StreamSubscription<double>? _levels;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _to = _Pose.of(widget.mood, widget.gaze);
    _frame.pose = _to;
    _listenToLevel();
    widget.beat?.addListener(_onBeat);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(AceOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood || oldWidget.gaze != widget.gaze) {
      _from = _frame.pose;
      _to = _Pose.of(widget.mood, widget.gaze);
      _blend = 0;
    }
    if (oldWidget.level != widget.level) _listenToLevel();
    if (oldWidget.beat != widget.beat) {
      oldWidget.beat?.removeListener(_onBeat);
      widget.beat?.addListener(_onBeat);
    }
    _syncMotion();
  }

  /// Runs the clock while motion is allowed; otherwise shows the mood still.
  void _syncMotion() {
    final still = !widget.animate || MediaQuery.disableAnimationsOf(context);
    if (still) {
      if (_ticker.isActive) _ticker.stop();
      _blend = 1;
      _frame
        ..time = 0
        ..spin = 0
        ..level = 0
        ..pulse = 0
        ..pose = _to
        ..changed();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _listenToLevel() {
    final previous = _levels;
    _levels = widget.level?.listen((value) {
      _targetLevel = value.isNaN ? 0.0 : math.max(0.0, math.min(1.0, value));
    });
    if (previous != null) unawaited(previous.cancel());
    if (widget.level == null) _targetLevel = 0;
  }

  void _onBeat() => _frame.pulse = 1;

  void _tick(Duration elapsed) {
    final dt = math.min(0.1, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    _blend = math.min(1.0, _blend + dt / 0.35);
    final pose = _Pose.lerp(_from, _to, Curves.easeInOut.transform(_blend));
    _frame
      ..time += dt
      ..spin += dt * 4.2 * pose.swirl
      ..level += (_targetLevel - _frame.level) * math.min(1.0, dt * 14)
      ..pulse = math.max(0.0, _frame.pulse - dt * 3.5)
      ..pose = pose
      ..changed();
  }

  @override
  void dispose() {
    widget.beat?.removeListener(_onBeat);
    final levels = _levels;
    if (levels != null) unawaited(levels.cancel());
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _AceOrbPainter(_frame, dark: Theme.of(context).brightness == Brightness.dark),
        ),
      ),
    );
  }
}

/// A soft coloured light inside the sphere, drifting back and forth.
@immutable
class _Blob {
  const _Blob(this.at, this.drift, this.size, this.period, this.color);

  /// Centre and drift in radii from the sphere's centre.
  final Offset at;
  final Offset drift;
  final double size;
  final double period;
  final Color color;
}

class _AceOrbPainter extends CustomPainter {
  _AceOrbPainter(this.frame, {required this.dark}) : super(repaint: frame);

  final _OrbFrame frame;
  final bool dark;

  static const Color _teal = Color(0xFF00B4A6);
  static const Color _green = Color(0xFF34C778);
  static const Color _ring = Color(0xFF00AA9C);
  static const List<Color> _body = [Color(0xFFC9F7F1), Color(0xFF5FDCD2), Color(0xFF00B4A6), Color(0xFF007F74)];
  static const List<double> _bodyStops = [0, 0.26, 0.58, 1];
  static const List<_Blob> _blobs = [
    _Blob(Offset(-0.60, 0.56), Offset(0.29, -0.23), 0.72, 9, Color(0x8C3FB4EE)),
    _Blob(Offset(0.52, -0.68), Offset(-0.26, 0.22), 0.60, 11, Color(0xB397F5E2)),
    _Blob(Offset(0.50, 0.50), Offset(-0.18, -0.14), 0.30, 13, Color(0x80FFC46B)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final pose = frame.pose;
    final t = frame.time;
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    double wave(double period) => math.sin(2 * math.pi * t / period);

    // Mic loudness, or a made-up voice while nothing is measured.
    final voice = frame.level > 0.02 ? frame.level : 0.35 + 0.25 * wave(1.1);
    final scale = 1 +
        0.03 * wave(4.2) * (1 - pose.listen) * (1 - pose.talk) +
        0.09 * voice * pose.listen +
        (0.02 + 0.018 * wave(0.76) + 0.04 * frame.pulse) * pose.talk;
    final r = radius * scale;

    _paintGlow(canvas, centre, radius, pose, wave(4.2));
    if (pose.listen > 0.01) _paintRings(canvas, centre, r, pose.listen, t);

    final body = Rect.fromCircle(center: centre, radius: r);
    canvas
      ..save()
      ..clipPath(Path()..addOval(body));
    final grey = pose.colour < 0.99;
    if (grey) {
      canvas.saveLayer(body.inflate(2), Paint()..colorFilter = ColorFilter.matrix(_saturation(pose.colour)));
    }
    canvas.drawRect(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.32, -0.44),
          radius: 0.98,
          colors: _body,
          stops: _bodyStops,
        ).createShader(body),
    );
    _paintBlobs(canvas, centre, r, t);
    if (pose.swirl > 0.01) {
      canvas.drawRect(
        body,
        Paint()
          ..shader = SweepGradient(
            colors: [
              const Color(0x00FFFFFF),
              Colors.white.withValues(alpha: 0.4 * pose.swirl),
              const Color(0x00FFFFFF),
              const Color(0x00FFFFFF),
            ],
            stops: const [0, 0.19, 0.42, 1],
            transform: GradientRotation(frame.spin),
          ).createShader(body),
      );
    }
    _paintShine(canvas, centre, r);
    canvas.drawRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x38FFFFFF), Color(0x00FFFFFF), Color(0x00004640), Color(0x52004640)],
          stops: [0, 0.35, 0.62, 1],
        ).createShader(body),
    );
    if (grey) canvas.restore();
    _paintEyes(canvas, centre, r, pose, t);
    canvas.restore();
  }

  void _paintGlow(Canvas canvas, Offset centre, double radius, _Pose pose, double breath) {
    final colour = Color.lerp(_teal, _green, pose.green)!;
    final strength = (dark ? 0.46 : 0.34) * pose.glow * (0.8 + 0.2 * breath);
    final reach = radius * 1.5 * (1 + 0.04 * breath);
    final area = Rect.fromCircle(center: centre, radius: reach);
    canvas.drawCircle(
      centre,
      reach,
      Paint()
        ..shader = RadialGradient(
          colors: [colour.withValues(alpha: strength), colour.withValues(alpha: 0)],
        ).createShader(area),
    );
  }

  void _paintRings(Canvas canvas, Offset centre, double r, double listen, double t) {
    final width = math.max(1.2, r * 0.035);
    for (var ring = 0; ring < 3; ring++) {
      final phase = (t / 1.8 + ring / 3) % 1;
      canvas.drawCircle(
        centre,
        r * (1 + 0.75 * phase),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = _ring.withValues(alpha: (1 - phase) * 0.55 * listen),
      );
    }
  }

  void _paintBlobs(Canvas canvas, Offset centre, double r, double t) {
    final blur = MaskFilter.blur(BlurStyle.normal, math.max(1.5, r * 0.14));
    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..rotate(frame.spin * 0.35);
    for (final blob in _blobs) {
      final swing = (1 - math.cos(2 * math.pi * t / blob.period)) / 2;
      canvas.drawCircle(
        (blob.at + blob.drift * swing) * r,
        blob.size * r,
        Paint()
          ..color = blob.color
          ..maskFilter = blur,
      );
    }
    canvas.restore();
  }

  void _paintShine(Canvas canvas, Offset centre, double r) {
    final spot = Rect.fromCircle(center: Offset.zero, radius: 0.22 * r);
    canvas
      ..save()
      ..translate(centre.dx - 0.32 * r, centre.dy - 0.58 * r)
      ..rotate(-24 * math.pi / 180)
      ..scale(0.76 / 0.44, 1)
      ..drawOval(
        spot,
        Paint()
          ..shader = const RadialGradient(colors: [Color(0xD9FFFFFF), Color(0x00FFFFFF)]).createShader(spot),
      )
      ..restore();
  }

  void _paintEyes(Canvas canvas, Offset centre, double r, _Pose pose, double t) {
    // Blinks now and then; not while listening, drooping or smiling.
    final closing = 1 - _blink(t, 5.6 - 3 * pose.swirl);
    final open = 1 - closing * (1 - pose.listen) * (1 - pose.droop) * (1 - pose.smile);
    final width = 0.2 * r;
    final height = 0.46 * r * pose.eyeHeight;
    final glow = r > 18;
    for (final side in const [-1.0, 1.0]) {
      final at = centre + Offset((side * 0.25 + pose.lookX) * r, (-0.07 + pose.lookY) * r);
      final shut = side < 0 ? pose.shutLeft : pose.shutRight;
      final eyeOpen = math.min(open, 1 - 0.9 * shut);
      final alpha = 1 - pose.smile;
      if (alpha > 0.01) {
        final eye = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: width, height: height),
          Radius.circular(width / 2),
        );
        canvas
          ..save()
          ..translate(at.dx, at.dy + height * 0.1)
          ..rotate(-side * pose.droop * 16 * math.pi / 180)
          ..scale(1, eyeOpen)
          ..translate(0, -height * 0.1);
        if (glow) {
          canvas.drawRRect(
            eye.inflate(width * 0.15),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.45 * alpha)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.35),
          );
        }
        canvas
          ..drawRRect(eye, Paint()..color = Colors.white.withValues(alpha: alpha))
          ..restore();
      }
      if (pose.smile > 0.01) {
        canvas.drawArc(
          Rect.fromCenter(center: at + Offset(0, 0.08 * r), width: 0.26 * r, height: 0.24 * r),
          math.pi,
          math.pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.4, r * 0.05)
            ..strokeCap = StrokeCap.round
            ..color = Colors.white.withValues(alpha: pose.smile),
        );
      }
    }
  }

  /// How open the eyes are at [t]: a quick blink once every [period] seconds.
  static double _blink(double t, double period) {
    final phase = (t / period) % 1;
    const start = 0.93;
    const middle = 0.955;
    const end = 0.98;
    if (phase < start || phase > end) return 1;
    final closing = phase < middle ? (phase - start) / (middle - start) : (end - phase) / (end - middle);
    return 1 - 0.9 * closing;
  }

  /// A colour matrix keeping [amount] of the saturation.
  static List<double> _saturation(double amount) {
    const red = 0.2126;
    const green = 0.7152;
    const blue = 0.0722;
    final rest = 1 - amount;
    return [
      red * rest + amount, green * rest, blue * rest, 0, 0,
      red * rest, green * rest + amount, blue * rest, 0, 0,
      red * rest, green * rest, blue * rest + amount, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  bool shouldRepaint(_AceOrbPainter oldDelegate) => oldDelegate.frame != frame || oldDelegate.dark != dark;
}
