/// Ace's words in the app: the greeting, how its name is read aloud, the
/// suggestions of an empty chat (built from the user's own devices) and the
/// look of a command's device.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../domain/models/device_model.dart';
import '../products/product_ui_profile.dart';
import '../products/widgets/product_scenes.dart' show ProductPalette;

/// How the phone's Vietnamese voice says "Ace" ("ây s"): a Vietnamese voice
/// cannot end a word on "s", so it reads these syllables instead.
const aceSpokenName = 'Ây-xơ';

final RegExp _aceWord = RegExp(r'(?<![\p{L}\p{N}])ace(?![\p{L}\p{N}])', caseSensitive: false, unicode: true);

/// [text] as the voice should read it.
String speakable(String text) => text.replaceAll(_aceWord, aceSpokenName);

/// The given name in a Vietnamese full name (its last word), or null.
String? givenName(String? fullName) {
  final words = (fullName ?? '').trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
  if (words.isEmpty) return null;
  final name = words.last;
  return name.length > 24 ? null : name;
}

/// "Chào buổi tối, Lâm!" at the hour of [now]; without a name, "Chào buổi tối!".
String aceGreeting(DateTime now, String? fullName) {
  final name = givenName(fullName);
  final part = switch (now.hour) {
    >= 4 && < 11 => 'buổi sáng',
    >= 11 && < 13 => 'buổi trưa',
    >= 13 && < 18 => 'buổi chiều',
    >= 18 => 'buổi tối',
    _ => null,
  };
  if (part == null) return name == null ? 'Xin chào!' : 'Chào $name!';
  return name == null ? 'Chào $part!' : 'Chào $part, $name!';
}

/// Something to ask on the empty chat: the message it sends and its icon.
@immutable
class AceSuggestion {
  const AceSuggestion(this.text, this.icon, this.hue);

  final String text;
  final IconData icon;

  /// The icon's colour; its circle is a light tint of it.
  final Color hue;
}

const Color _amber = Color(0xFFB86E00);

/// When nothing about the home fits, or to fill the four places.
const List<AceSuggestion> _general = [
  AceSuggestion('Mình nên dùng gói trợ lý nào?', LucideIcons.zap, _amber),
  AceSuggestion('Gợi ý cách tiết kiệm điện trong nhà', Icons.lightbulb_outline_rounded, Color(0xFF279857)),
  AceSuggestion('Kể một chuyện vui đi', Icons.sentiment_satisfied_alt_rounded, Color(0xFF4A4ED6)),
  AceSuggestion('Nhà thông minh giúp gì cho mình?', LucideIcons.home, Color(0xFF1F7FE0)),
];

/// The day a rain question is about at the hour of [now].
String _rainDay(DateTime now) => switch (now.hour) {
      >= 4 && < 11 => 'Hôm nay',
      >= 11 && < 17 => 'Chiều nay',
      >= 17 && < 21 => 'Tối nay',
      _ => 'Ngày mai',
    };

/// Up to four things to ask, from what the user has: their doors, the
/// weather when the home has a location, the awning, the garden, the
/// kitchen, a schedule; general questions fill the rest.
List<AceSuggestion> aceSuggestions({
  required List<DeviceModel> devices,
  required bool weather,
  required DateTime now,
}) {
  bool has(String profile) => devices.any((device) => device.uiProfile == profile);
  final doors = devices.where((device) => device.uiProfile == ProductUiProfile.entranceController).toList();
  final list = <AceSuggestion>[
    if (doors.length == 1) AceSuggestion('${doors.single.name} đã khóa chưa?', LucideIcons.lock, ProductPalette.door.deep),
    if (doors.length > 1) AceSuggestion('Các cửa đã khóa hết chưa?', LucideIcons.lock, ProductPalette.door.deep),
    if (weather) AceSuggestion('${_rainDay(now)} có mưa không?', LucideIcons.cloudRain, ProductPalette.roof.deep),
    if (has(ProductUiProfile.roofController)) AceSuggestion('Đóng mái che', Icons.umbrella_rounded, ProductPalette.roof.deep),
    if (has(ProductUiProfile.irrigationManager)) AceSuggestion('Tưới vườn 10 phút', LucideIcons.sprout, ProductPalette.garden.deep),
    if (has(ProductUiProfile.hazardMonitor)) AceSuggestion('Bếp có an toàn không?', LucideIcons.shieldCheck, ProductPalette.kitchen.deep),
    if (doors.isNotEmpty) const AceSuggestion('Mỗi tối 10 giờ khóa cửa', LucideIcons.clock, _amber),
    ..._general,
  ];
  return list.take(4).toList();
}

/// The icon and colour of a command's device (found by its name), or of a scene.
({IconData icon, Color hue}) actionLook(String kind, String target, List<DeviceModel> devices) {
  const teal = Color(0xFF00897E);
  if (kind == 'scene') return (icon: Icons.play_arrow_rounded, hue: teal);
  final device = devices.where((item) => item.name == target).firstOrNull;
  return switch (device?.uiProfile) {
    ProductUiProfile.entranceController => (icon: LucideIcons.lock, hue: ProductPalette.door.deep),
    ProductUiProfile.roofController => (icon: Icons.umbrella_rounded, hue: ProductPalette.roof.deep),
    ProductUiProfile.irrigationManager => (icon: LucideIcons.sprout, hue: ProductPalette.garden.deep),
    ProductUiProfile.hazardMonitor => (icon: LucideIcons.flame, hue: ProductPalette.kitchen.deep),
    ProductUiProfile.securityCamera => (icon: LucideIcons.camera, hue: ProductPalette.camera.deep),
    _ => (icon: device?.icon ?? LucideIcons.box, hue: teal),
  };
}
