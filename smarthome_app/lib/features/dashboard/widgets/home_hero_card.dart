import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/widgets/widgets.dart';
import '../../../domain/models/device_model.dart';
import '../../products/product_ui_registry.dart';
import '../../products/widgets/product_card.dart';
import '../../weather/data/weather_models.dart';
import '../../weather/providers/weather_providers.dart';
import '../../weather/weather_labels.dart';

/// How the home is doing, read from every device the way its card reads it.
class HomeSummary {
  const HomeSummary({
    required this.total,
    required this.online,
    required this.offline,
    required this.alarms,
    required this.attention,
    required this.hubs,
    this.firstAlarm,
    this.firstAttention,
  });

  factory HomeSummary.of(List<DeviceModel> devices) {
    var online = 0;
    var offline = 0;
    var alarms = 0;
    var attention = 0;
    String? firstAlarm;
    String? firstAttention;
    for (final device in devices) {
      if (device.status == DeviceStatus.offline) {
        offline++;
        continue;
      }
      online++;
      final data = productUiRegistry.cardDataOf(device);
      if (data == null) continue;
      if (data.tone == ProductTone.alarm) {
        alarms++;
        firstAlarm ??= '${data.status} · ${device.name}';
      } else if (data.tone == ProductTone.attention) {
        attention++;
        firstAttention ??= '${data.concern ?? data.status} · ${device.name}';
      }
    }
    return HomeSummary(
      total: devices.length,
      online: online,
      offline: offline,
      alarms: alarms,
      attention: attention,
      hubs: devices.where((device) => device.topology?.isHub == true).length,
      firstAlarm: firstAlarm,
      firstAttention: firstAttention,
    );
  }

  final int total;
  final int online;
  final int offline;
  final int alarms;
  final int attention;
  final int hubs;

  /// "Phát hiện lửa · Bếp" for the first device in alarm.
  final String? firstAlarm;

  /// "Đã mở khóa · Cửa chính" for the first device worth a look (what its
  /// card says, or why it asks for a look: "Bể đã cạn · Tưới vườn").
  final String? firstAttention;

  /// The sentence on the home card.
  String get headline {
    if (total == 0) return 'Chưa có thiết bị';
    if (alarms > 0) return alarms == 1 ? firstAlarm! : '$alarms thiết bị đang báo động';
    if (attention > 0) return attention == 1 ? firstAttention ?? '1 thiết bị cần chú ý' : '$attention thiết bị cần chú ý';
    if (offline > 0) return '$offline thiết bị mất kết nối';
    return 'Mọi thứ đều ổn';
  }
}

/// Sky colours of the home card: by time of day, or rain at any hour.
enum _Sky { morning, day, dusk, night, rain }

const _rainy = {'Mưa', 'Mưa to', 'Mưa rào', 'Mưa phùn', 'Dông'};

_Sky _skyAt(DateTime now, WeatherSummary? weather) {
  if (weather != null && (weather.raining || _rainy.contains(weather.description))) return _Sky.rain;
  final hour = now.hour;
  if (hour >= 5 && hour < 11) return _Sky.morning;
  if (hour >= 11 && hour < 17) return _Sky.day;
  if (hour >= 17 && hour < 19) return _Sky.dusk;
  return _Sky.night;
}

/// The top of Tổng quan: the weather at home in the colours of the sky
/// (morning, afternoon, dusk, night or rain) and how the home is doing.
/// Opens the home location page; without weather it shows the home alone.
class HomeHeroCard extends ConsumerWidget {
  const HomeHeroCard({super.key, required this.devices});

  /// Null while the devices load.
  final List<DeviceModel>? devices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeWeatherProvider).valueOrNull;
    final weatherOn = home?.enabled ?? false;
    final location = weatherOn ? home?.location : null;
    final weather = location == null ? null : home?.weather;
    final sky = _skyAt(DateTime.now(), weather);
    final list = devices;
    // No device yet: the page below says what to do, the card does not repeat it.
    final summary = list == null || list.isEmpty ? null : HomeSummary.of(list);

    final (colors, stops) = _skyColors(context, sky);
    // The texts in dark ink on a light sky (morning, a bright afternoon,
    // dusk) and in white on a deep one (night, rain), so they always read.
    final lightSky = Color.lerp(colors[0], colors[1], 0.5)!.computeLuminance() > 0.3;
    final ink = lightSky ? _darkInk : Colors.white;
    final shadows = lightSky ? null : const [Shadow(color: Color(0x40000000), offset: Offset(0, 1), blurRadius: 6)];
    final textStyle = context.textTheme;
    final big = textStyle.headlineLarge?.copyWith(
      fontSize: 40,
      fontWeight: FontWeight.w700,
      height: 1,
      letterSpacing: -1,
      color: ink,
      shadows: shadows,
    );
    final title = textStyle.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: ink, height: 1.2, shadows: shadows);
    final line = textStyle.titleSmall?.copyWith(color: ink, shadows: shadows);
    final small = textStyle.bodySmall?.copyWith(
      color: ink.withValues(alpha: lightSky ? 0.8 : 0.9),
      shadows: shadows,
    );

    final List<Widget> lines;
    // What a screen reader says for the card (it opens the home location).
    final String spoken;
    var statusChip = true;
    if (!weatherOn) {
      // No weather on this server: the home alone.
      statusChip = false;
      spoken = '';
      // The chips below say how many are online.
      lines = [
        Text(summary?.headline ?? 'Nhà của bạn', maxLines: 2, overflow: TextOverflow.ellipsis, style: title),
      ];
    } else if (location == null) {
      spoken = 'Đặt vị trí nhà để xem thời tiết, tự động hóa theo mưa nắng và hỏi trợ lý';
      lines = [
        Text('Đặt vị trí nhà', style: title),
        const SizedBox(height: 4),
        Text(
          'để xem thời tiết, tự động hóa theo mưa nắng và hỏi trợ lý',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: small,
        ),
      ];
    } else if (weather == null) {
      spoken = '${location.place}, đang lấy dự báo thời tiết';
      lines = [
        Text(location.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: title),
        const SizedBox(height: 4),
        Text('Đang lấy dự báo thời tiết…', style: small),
      ];
    } else {
      final forecast = [
        if (WeatherLabels.today(weather) != null) WeatherLabels.today(weather)!,
        weather.rainText,
        if (weather.isMock) 'giả lập',
      ].join(' · ');
      spoken = [WeatherLabels.now(weather), location.place, forecast].where((part) => part.isNotEmpty).join(', ');
      lines = [
        Text(weather.temperature == null ? '—' : '${weather.temperature}°C', style: big),
        const SizedBox(height: 6),
        Text(
          [if (weather.description != null) weather.description!, location.place].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: line,
        ),
        const SizedBox(height: 2),
        Text(forecast, maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
      ];
    }

    final chips = <Widget>[
      if (summary != null && statusChip) _statusChip(summary, ink),
      if (summary != null) _HeroChip(label: '${summary.online}/${summary.total} trực tuyến', ink: ink),
      if (summary != null && summary.hubs > 0) _HeroChip(label: '${summary.hubs} thiết bị trung tâm', ink: ink),
    ];
    final icon = _icon(sky, weather);
    final Color iconColor;
    if (sky == _Sky.rain) {
      iconColor = Colors.white.withValues(alpha: 0.92);
    } else if (!lightSky) {
      iconColor = const Color(0xFFFFE08A);
    } else {
      // A white cloud, an amber sun: both show on a light sky.
      iconColor = icon == Icons.cloud_rounded || icon == Icons.wb_cloudy_rounded ? Colors.white : const Color(0xFFF59E0B);
    }

    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
          stops: stops,
        ),
        boxShadow: [
          BoxShadow(
            color: context.isDark ? Colors.black.withValues(alpha: 0.35) : _glow(sky).withValues(alpha: 0.35),
            offset: const Offset(0, 12),
            blurRadius: 24,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _SkyPainter(sky))),
            Positioned(
              right: 20,
              top: 18,
              child: Icon(
                icon,
                size: 52,
                color: iconColor,
                shadows: const [Shadow(color: Color(0xB3FFD666), blurRadius: 22)],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 150),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Keep the lines clear of the sky icon, and the chips
                    // below it (the lines can be a single title).
                    Padding(
                      padding: const EdgeInsets.only(right: 64),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: lines,
                        ),
                      ),
                    ),
                    if (chips.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(spacing: 6, runSpacing: 6, children: chips),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (!weatherOn) return card;
    void open() => context.push(AppRoutes.profileHomeLocation);
    return Semantics(
      button: true,
      label: [
        spoken,
        if (summary != null) summary.headline,
        if (summary != null) '${summary.online}/${summary.total} thiết bị trực tuyến',
      ].join('. '),
      onTap: open,
      excludeSemantics: true,
      child: GestureDetector(onTap: open, child: card),
    );
  }

  /// The texts on a light sky.
  static const Color _darkInk = Color(0xFF1B2540);

  static Widget _statusChip(HomeSummary summary, Color ink) {
    if (summary.alarms > 0) {
      return _HeroChip(
        label: summary.headline,
        icon: Icons.local_fire_department_rounded,
        ink: ink,
        emphasis: const Color(0xFFC62828),
      );
    }
    if (summary.attention > 0) {
      return _HeroChip(label: summary.headline, icon: Icons.error_outline_rounded, ink: ink, emphasis: const Color(0xFFB45F00));
    }
    if (summary.offline > 0) {
      return _HeroChip(label: summary.headline, icon: Icons.wifi_off_rounded, ink: ink, emphasis: const Color(0xFF52606A));
    }
    return _HeroChip(label: summary.headline, icon: Icons.check_circle_rounded, ink: ink);
  }

  /// The sky's colours as shown in the current theme, and their stops.
  static (List<Color>, List<double>?) _skyColors(BuildContext context, _Sky sky) {
    final List<Color> colors;
    List<double>? stops;
    switch (sky) {
      case _Sky.morning:
        colors = const [Color(0xFFFFB48A), Color(0xFFFFD6A0), Color(0xFF7CC6F6)];
        stops = const [0.0, 0.35, 1.0];
      case _Sky.day:
        colors = const [Color(0xFF13B5A7), Color(0xFF1E9BD7)];
      case _Sky.dusk:
        colors = const [Color(0xFFFF9B5E), Color(0xFFF06D8B), Color(0xFF7B5BD6)];
        stops = const [0.0, 0.45, 1.0];
      case _Sky.night:
        colors = const [Color(0xFF1E2C66), Color(0xFF3A2275)];
      case _Sky.rain:
        colors = const [Color(0xFF6E87A3), Color(0xFF3E5470)];
    }
    return ([for (final color in colors) ColorCard.shade(context, color)], stops);
  }

  static Color _glow(_Sky sky) => switch (sky) {
        _Sky.morning => const Color(0xFFE98B5C),
        _Sky.day => const Color(0xFF138CAA),
        _Sky.dusk => const Color(0xFFB0507A),
        _Sky.night => const Color(0xFF1E2C66),
        _Sky.rain => const Color(0xFF3E5470),
      };

  static IconData _icon(_Sky sky, WeatherSummary? weather) {
    final night = sky == _Sky.night;
    switch (weather?.description) {
      case 'Dông':
        return Icons.flash_on_rounded;
      case 'Nhiều mây' || 'Sương mù':
        return Icons.cloud_rounded;
      case 'Ít mây':
        return night ? Icons.nights_stay_rounded : Icons.wb_cloudy_rounded;
    }
    if (sky == _Sky.rain) return Icons.water_drop_rounded;
    return night ? Icons.nightlight_round : Icons.wb_sunny_rounded;
  }
}

/// A chip on the home card in the card's [ink]; [emphasis] makes it white
/// with text in that colour (something to look at).
class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.label, required this.ink, this.icon, this.emphasis});

  final String label;
  final Color ink;
  final IconData? icon;
  final Color? emphasis;

  @override
  Widget build(BuildContext context) {
    final emphasis = this.emphasis;
    final color = emphasis ?? ink;
    final Color background;
    if (emphasis != null) {
      background = Colors.white.withValues(alpha: 0.94);
    } else if (ink == Colors.white) {
      background = Colors.white.withValues(alpha: 0.2);
    } else {
      background = ink.withValues(alpha: 0.1);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft light, stars at night and rain streaks behind the home card. Stars
/// and streaks stay where no text or chip can be (above the text, beside
/// the sky icon), so none reads as a dot or a slash in a line.
class _SkyPainter extends CustomPainter {
  const _SkyPainter(this.sky);

  final _Sky sky;

  /// From the left as a share of the width (the strip above the text), or
  /// from the right in pixels when negative (beside the icon).
  static const List<Offset> _stars = [
    Offset(0.34, 8), Offset(0.50, 5), Offset(0.62, 11), Offset(0.76, 6),
    Offset(-10, 30), Offset(-8, 62), Offset(-78, 40), Offset(-80, 66),
  ];
  static const List<Offset> _rain = [
    Offset(0.36, 2), Offset(0.52, 0), Offset(0.66, 3),
    Offset(-8, 20), Offset(-6, 50), Offset(-76, 24), Offset(-78, 52),
  ];

  static Offset _at(Offset p, double width) => Offset(p.dx < 0 ? width + p.dx : p.dx * width, p.dy);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawCircle(
      Offset(w - 30, h + 40),
      110,
      Paint()..color = Colors.white.withValues(alpha: 0.08),
    );
    switch (sky) {
      case _Sky.morning || _Sky.day || _Sky.dusk:
        final sun = Offset(w - 46, 44);
        canvas.drawCircle(
          sun,
          70,
          Paint()
            ..shader = const RadialGradient(colors: [Color(0x8CFFD666), Color(0x00FFD666)])
                .createShader(Rect.fromCircle(center: sun, radius: 70)),
        );
      case _Sky.night:
        final star = Paint()..color = Colors.white.withValues(alpha: 0.85);
        for (final p in _stars) {
          canvas.drawCircle(_at(p, w), 1.5, star);
        }
      case _Sky.rain:
        final streak = Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        for (final p in _rain) {
          final start = _at(p, w);
          canvas.drawLine(start, start.translate(-3, 11), streak);
        }
    }
  }

  @override
  bool shouldRepaint(_SkyPainter oldDelegate) => oldDelegate.sky != sky;
}
