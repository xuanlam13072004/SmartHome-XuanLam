// lib/core/tokens/app_typography.dart
//
// Typography system: Be Vietnam Pro (display/headline/title) + Inter (body/label).
// 2 phông: Be Vietnam Pro cho tiêu đề (đủ chữ tiếng Việt: Outfit trước đây thiếu ử, ổ, ợ, ư, ơ, ạ, ệ…
// nên máy lấy các chữ đó từ phông khác, lệch nét), Inter cho nội dung.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class AppTypography {
  /// Kiểu chữ đơn cách dành riêng cho lưới ký tự của LCD vật lý.
  static const TextStyle lcdCharacter = TextStyle(
    fontFamily: 'monospace',
    fontSize: 13,
    fontWeight: FontWeight.w700,
    height: 1,
  );

  /// Tạo TextTheme đầy đủ M3 với font pairing: Be Vietnam Pro + Inter.
  /// [colorScheme] để set màu mặc định cho text.
  static TextTheme buildTextTheme(ColorScheme colorScheme) {
    final interBase = GoogleFonts.interTextTheme(
      ThemeData(brightness: colorScheme.brightness).textTheme,
    );

    return interBase.copyWith(
      // ── Display (Be Vietnam Pro — large, expressive) ───────────────────────
      displayLarge: GoogleFonts.beVietnamPro(
        fontSize: 57,
        fontWeight: FontWeight.w300,
        letterSpacing: -0.5,
        color: colorScheme.onSurface,
      ),
      displayMedium: GoogleFonts.beVietnamPro(
        fontSize: 45,
        fontWeight: FontWeight.w300,
        letterSpacing: -0.25,
        color: colorScheme.onSurface,
      ),
      displaySmall: GoogleFonts.beVietnamPro(
        fontSize: 36,
        fontWeight: FontWeight.w400,
        color: colorScheme.onSurface,
      ),

      // ── Headline (Be Vietnam Pro — section titles, prominent) ──────────────
      headlineLarge: GoogleFonts.beVietnamPro(
        fontSize: 32,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: colorScheme.onSurface,
      ),
      headlineMedium: GoogleFonts.beVietnamPro(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: colorScheme.onSurface,
      ),
      headlineSmall: GoogleFonts.beVietnamPro(
        fontSize: 24,
        fontWeight: FontWeight.w600,
        color: colorScheme.onSurface,
      ),

      // ── Title (Be Vietnam Pro — card titles, nav items) ────────────────────
      titleLarge: GoogleFonts.beVietnamPro(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: colorScheme.onSurface,
      ),
      titleMedium: GoogleFonts.beVietnamPro(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: colorScheme.onSurface,
      ),
      titleSmall: GoogleFonts.beVietnamPro(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: colorScheme.onSurface,
      ),

      // ── Body (Inter — readable, comfortable) ──────────────────────────────
      bodyLarge: interBase.bodyLarge?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.15,
        height: 1.5,
        color: colorScheme.onSurface,
      ),
      bodyMedium: interBase.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.15,
        height: 1.45,
        color: colorScheme.onSurface,
      ),
      bodySmall: interBase.bodySmall?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.3,
        height: 1.4,
        color: colorScheme.onSurfaceVariant,
      ),

      // ── Label (Inter — buttons, chips, badges) ────────────────────────────
      labelLarge: interBase.labelLarge?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        color: colorScheme.onSurface,
      ),
      labelMedium: interBase.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.4,
        color: colorScheme.onSurfaceVariant,
      ),
      labelSmall: interBase.labelSmall?.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.4,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}
