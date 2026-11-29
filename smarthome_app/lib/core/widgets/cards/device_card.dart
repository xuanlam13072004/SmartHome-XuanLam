import 'package:flutter/material.dart';

import '../indicators/status_badge.dart';
import 'color_card.dart';

/// Thẻ thiết bị chung, cho thiết bị chưa có giao diện riêng: cùng kiểu với
/// thẻ sản phẩm (màu riêng, chữ trắng). Đang bật màu xanh ngọc, tắt màu xám
/// xanh, ngoại tuyến xám và mờ đi.
class DeviceCard extends StatelessWidget {
  const DeviceCard({
    super.key,
    required this.title,
    required this.icon,
    required this.status,
    this.subtitle,
    this.iconColor,
    this.actionWidget,
    this.onTap,
    this.facts = const [],
    this.isPrimaryOn = false,
  });

  final String title;
  final IconData icon;
  final DeviceStatus status;

  /// Trạng thái dưới tên ("Đang bật"); mặc định theo [isPrimaryOn].
  final String? subtitle;

  /// Màu thẻ khi thiết bị đang bật (mặc định: xanh ngọc của app).
  final Color? iconColor;

  /// Nút điều khiển ở góc trên bên phải (công tắc bật/tắt).
  final Widget? actionWidget;
  final VoidCallback? onTap;

  /// Tối đa 2 số đo ở cuối thẻ ("28.5°C", "Độ sáng 80%").
  final List<String> facts;

  /// Thiết bị đang bật (primary capability ON).
  final bool isPrimaryOn;

  static const Color _onDeep = Color(0xFF00897E);
  static const Color _offLight = Color(0xFFA3B1BB);
  static const Color _offDeep = Color(0xFF5B6B76);
  static const Color _offlineLight = Color(0xFFC5CED4);
  static const Color _offlineDeep = Color(0xFF8D9BA3);

  String _state(bool isOffline) {
    if (isOffline) return 'Ngoại tuyến';
    return subtitle ?? (isPrimaryOn ? 'Đang bật' : 'Trực tuyến');
  }

  @override
  Widget build(BuildContext context) {
    final isOffline = status == DeviceStatus.offline;
    final isOn = isPrimaryOn && !isOffline;
    final onDeep = iconColor ?? _onDeep;
    final light = isOffline
        ? _offlineLight
        : isOn
            ? Color.lerp(onDeep, Colors.white, 0.38)!
            : _offLight;
    final deep = isOffline
        ? _offlineDeep
        : isOn
            ? onDeep
            : _offDeep;
    final state = _state(isOffline);
    final action = actionWidget;
    return ColorCard(
      light: light,
      deep: deep,
      dimmed: isOffline,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ColorCardIcon(icon: icon, color: deep),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.topRight,
                  child: action ?? ColorCardStatus(label: state, color: deep, live: isOn),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ColorCard.nameStyle(context),
          ),
          if (action != null) ...[
            const SizedBox(height: 3),
            Text(
              state,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ColorCard.eyebrowStyle(context)?.copyWith(fontSize: 11, letterSpacing: 0.2),
            ),
          ],
          const Spacer(),
          ColorCardFacts(facts: facts),
        ],
      ),
    );
  }
}
