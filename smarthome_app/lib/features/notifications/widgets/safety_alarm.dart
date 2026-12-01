import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/utils/time_format.dart';

/// Fire, gas or smoke reported by a device while the app is open.
class SafetyAlarm {
  const SafetyAlarm({
    required this.mac,
    required this.deviceName,
    required this.title,
    required this.at,
    this.icon = LucideIcons.alertTriangle,
  });

  /// Device events that open the full-screen alarm: critical ones of the
  /// "safety" category (gas, smoke, flame, the hazard controller's incident).
  /// Other warnings stay a strip at the bottom of the screen.
  static bool raises({required String? category, required String? severity}) =>
      category == 'safety' && severity == 'critical';

  /// Flame for fire, fog for smoke, a warning sign for the rest.
  static IconData iconFor(String eventName, Map<String, dynamic> data) {
    final cause = eventName == 'incident_started' ? '${data['cause']}' : eventName;
    return switch (cause) {
      'flame' || 'flame_detected' => LucideIcons.flame,
      'smoke' || 'smoke_threshold_crossed' => LucideIcons.cloudFog,
      _ => LucideIcons.alertTriangle,
    };
  }

  final String mac;
  final String deviceName;
  final String title;
  final DateTime at;
  final IconData icon;

  bool sameAs(SafetyAlarm other) => other.mac == mac && other.title == title;
}

/// Shows [alarms] full screen until the user answers; newest first. Alarms
/// added while it is open appear on it (no second screen). Returns the mac of
/// the device to open ("Xem thiết bị"), or null ("Tôi đã biết", Back).
Future<String?> showSafetyAlarm(BuildContext context, ValueListenable<List<SafetyAlarm>> alarms) =>
    showGeneralDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierLabel: 'Báo động',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, __) => SafetyAlarmView(alarms: alarms),
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      ),
    );

/// The full-screen alarm: what happened, on which device and when, then
/// "Xem thiết bị" and "Tôi đã biết".
class SafetyAlarmView extends StatefulWidget {
  const SafetyAlarmView({super.key, required this.alarms});

  final ValueListenable<List<SafetyAlarm>> alarms;

  /// Deep red with white text (contrast 5:1 and more).
  static const Color top = Color(0xFFD32F2F);
  static const Color bottom = Color(0xFFB71C1C);

  @override
  State<SafetyAlarmView> createState() => _SafetyAlarmViewState();
}

class _SafetyAlarmViewState extends State<SafetyAlarmView> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [SafetyAlarmView.top, SafetyAlarmView.bottom],
          ),
        ),
        child: SafeArea(
          child: ValueListenableBuilder<List<SafetyAlarm>>(
            valueListenable: widget.alarms,
            builder: (context, alarms, _) {
              if (alarms.isEmpty) return const SizedBox.shrink();
              final latest = alarms.first;
              final earlier = alarms.skip(1).take(3).toList();
              return LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: math.max(0.0, box.maxHeight - 44)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 32),
                            Center(child: _Beacon(pulse: _pulse, icon: latest.icon)),
                            const SizedBox(height: 32),
                            Text(
                              'BÁO ĐỘNG AN TOÀN',
                              textAlign: TextAlign.center,
                              style: text.labelLarge?.copyWith(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.6,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                latest.title,
                                textAlign: TextAlign.center,
                                style: text.headlineMedium?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  height: 1.2,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '${latest.deviceName} · lúc ${TimeFormat.clock(latest.at)}',
                              textAlign: TextAlign.center,
                              style: text.titleMedium?.copyWith(color: Colors.white.withValues(alpha: 0.92)),
                            ),
                            if (earlier.isNotEmpty) ...[
                              const SizedBox(height: 28),
                              _Earlier(alarms: earlier),
                            ],
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 32),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FilledButton(
                                onPressed: () => Navigator.of(context).pop(latest.mac),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: SafetyAlarmView.bottom,
                                  minimumSize: const Size.fromHeight(56),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                  textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                                ),
                                child: const Text('Xem thiết bị'),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: () => Navigator.of(context).pop(),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white, width: 1.5),
                                  minimumSize: const Size.fromHeight(56),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                  textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                                ),
                                child: const Text('Tôi đã biết'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The icon in a white disc, with rings spreading out (still when the phone
/// asks for less motion).
class _Beacon extends StatelessWidget {
  const _Beacon({required this.pulse, required this.icon});

  final Animation<double> pulse;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 168,
      child: AnimatedBuilder(
        animation: pulse,
        builder: (context, child) => Stack(
          alignment: Alignment.center,
          children: [
            for (final shift in const [0.0, 0.5])
              _ring((pulse.value + shift) % 1),
            child!,
          ],
        ),
        child: Container(
          width: 96,
          height: 96,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Icon(icon, size: 46, color: SafetyAlarmView.bottom),
        ),
      ),
    );
  }

  Widget _ring(double t) => Container(
        width: 96 + 72 * t,
        height: 96 + 72 * t,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.22 * (1 - t)),
        ),
      );
}

/// Alarms that came before the newest one, while the screen was open.
class _Earlier extends StatelessWidget {
  const _Earlier({required this.alarms});

  final List<SafetyAlarm> alarms;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.white, height: 1.35);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Cũng vừa báo',
              style: style?.copyWith(fontWeight: FontWeight.w700, color: Colors.white.withValues(alpha: 0.85)),
            ),
            for (final alarm in alarms)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${alarm.deviceName}: ${alarm.title} · ${TimeFormat.clock(alarm.at)}', style: style),
              ),
          ],
        ),
      ),
    );
  }
}
