import 'package:flutter/material.dart';

import '../../../core/widgets/widgets.dart';
import '../../../domain/models/device_model.dart';
import 'product_scenes.dart';

export 'product_scenes.dart';

/// How much a device asks for attention; Tổng quan sums these up.
enum ProductTone {
  /// Normal.
  calm,

  /// Doing something: watering, moving, locking, streaming.
  active,

  /// Worth a look: not locked, a sensor fault, no water, the siren.
  attention,

  /// A danger to see now: fire, gas.
  alarm,
}

/// What a Product's card shows, read from its capabilities by the Product
/// (product_mini_cards.dart, the camera): [ProductCard] draws it and
/// Tổng quan reads its [tone].
class ProductCardData {
  const ProductCardData({
    required this.scene,
    required this.icon,
    required this.eyebrow,
    required this.status,
    required this.tone,
    required this.facts,
    this.concern,
  });

  /// The Product's little world; its type also picks the card colour.
  final ProductScene scene;
  final IconData icon;

  /// The Product type ("CỬA CHÍNH").
  final String eyebrow;
  final String status;
  final ProductTone tone;

  /// Why it asks for a look when [status] does not say it ("Bể đã cạn"
  /// while the garden rests). Tổng quan and Ace's welcome show this (else
  /// the state) with the device: "Bể đã cạn · Tưới vườn". The assistant is
  /// told the same (api-gateway `modules/assistant/attention.ts`).
  final String? concern;

  /// Up to two short facts ("Gas 23%", "30°C"), the one that matters more
  /// first: a narrow card shows only that one.
  final List<String> facts;
}

/// The card of a Product on Tổng quan and in a room ("Màu riêng từng loại"):
/// its own colour and scene, the state and two facts. Offline: grey and
/// faded; alarm: red with a slow pulse; worth a look: the state in amber.
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.device,
    required this.data,
    required this.onTap,
  });

  final DeviceModel device;
  final ProductCardData data;
  final VoidCallback onTap;

  /// The state of a device worth a look, as on the home card's chip.
  static const Color _attention = Color(0xFFB45F00);

  @override
  Widget build(BuildContext context) {
    final offline = device.status == DeviceStatus.offline;
    final alarm = !offline && data.tone == ProductTone.alarm;
    final palette = offline
        ? ProductPalette.offline
        : alarm
            ? ProductPalette.alarm
            : ProductPalette.of(data.scene);
    final status = offline ? 'Ngoại tuyến' : data.status;
    final tone = offline ? ProductTone.calm : data.tone;
    return ColorCard(
      light: palette.light,
      deep: palette.deep,
      alarm: alarm,
      dimmed: offline,
      onTap: onTap,
      semanticLabel: [data.eyebrow, device.name, status, ...data.facts].join(', '),
      background: ProductSceneView(
        scene: data.scene,
        color: ColorCard.shade(context, palette.deep),
        dimmed: offline,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ColorCardIcon(icon: data.icon, color: palette.deep),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.topRight,
                  child: ColorCardStatus(
                    label: status,
                    color: tone == ProductTone.attention ? _attention : palette.deep,
                    live: tone == ProductTone.active || tone == ProductTone.alarm,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Text(
            data.eyebrow,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ColorCard.eyebrowStyle(context),
          ),
          const SizedBox(height: 3),
          Text(
            device.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ColorCard.nameStyle(context),
          ),
          const Spacer(),
          ColorCardFacts(facts: data.facts),
        ],
      ),
    );
  }
}
