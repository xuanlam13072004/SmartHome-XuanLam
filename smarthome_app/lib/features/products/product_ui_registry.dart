import 'package:flutter/material.dart';

import '../../domain/models/device_model.dart';
import '../../domain/models/product_model.dart';
import '../camera/widgets/security_camera_product.dart';
import 'product_ui_profile.dart';
import 'widgets/entrance_product_page.dart';
import 'widgets/hazard_product_page.dart';
import 'widgets/irrigation_product_page.dart';
import 'widgets/product_card.dart';
import 'widgets/product_detail_views.dart';
import 'widgets/product_mini_cards.dart';
import 'widgets/roof_product_page.dart';

/// Single dispatch point for Product-specific compositions: the card on
/// Tổng quan and in a room ([cardDataOf] → [ProductCard]) and the page.
/// Capability widgets remain catalog-driven and reusable inside each view.
class ProductUiRegistry {
  const ProductUiRegistry();

  Widget buildMiniCard(
    BuildContext context, {
    required DeviceModel device,
    required VoidCallback onTap,
    required ProductCapabilityChanged onCapabilityChanged,
  }) {
    final data = cardDataOf(device);
    if (data == null) {
      return GenericProductMiniCard(
        device: device,
        onTap: onTap,
        onCapabilityChanged: onCapabilityChanged,
      );
    }
    return ProductCard(device: device, data: data, onTap: onTap);
  }

  /// What the card of [device] shows, read from its capabilities; null for a
  /// device shown with the generic card. Tổng quan also sums up the tones.
  ProductCardData? cardDataOf(DeviceModel device) => switch (_supportedProfile(device)) {
        ProductUiProfile.entranceController => entranceCardData(device),
        ProductUiProfile.roofController => roofCardData(device),
        ProductUiProfile.hazardMonitor => hazardCardData(device),
        ProductUiProfile.irrigationManager => irrigationCardData(device),
        ProductUiProfile.securityCamera => cameraCardData(device),
        _ => null,
      };

  /// [activitySection] is the device history, built by the caller (owner
  /// only); pages place it last.
  Widget buildDetail(
    BuildContext context, {
    required DeviceModel device,
    required ProductCapabilityChanged onCapabilityChanged,
    Future<void> Function(DeviceCredentialDefinition credential)?
        onReplaceCredential,
    Widget? activitySection,
  }) {
    final profile = _supportedProfile(device);
    return switch (profile) {
      ProductUiProfile.entranceController => EntranceProductDetail(
          device: device,
          onCapabilityChanged: onCapabilityChanged,
          onReplaceCredential: onReplaceCredential,
          activitySection: activitySection,
        ),
      ProductUiProfile.roofController => RoofProductDetail(
          device: device,
          onCapabilityChanged: onCapabilityChanged,
          activitySection: activitySection,
        ),
      ProductUiProfile.hazardMonitor => HazardProductDetail(
          device: device,
          onCapabilityChanged: onCapabilityChanged,
          activitySection: activitySection,
        ),
      ProductUiProfile.irrigationManager => IrrigationProductDetail(
          device: device,
          onCapabilityChanged: onCapabilityChanged,
          activitySection: activitySection,
        ),
      ProductUiProfile.securityCamera => SecurityCameraProductDetail(
          device: device,
        ),
      _ => GenericProductDetail(
          device: device,
          onCapabilityChanged: onCapabilityChanged,
        ),
    };
  }

  /// Whether the page for [device] shows a device history section.
  bool hasActivity(DeviceModel device) => const {
        ProductUiProfile.entranceController,
        ProductUiProfile.roofController,
        ProductUiProfile.hazardMonitor,
        ProductUiProfile.irrigationManager,
      }.contains(_supportedProfile(device));

  /// The UI profile [device] is shown with (generic when unsupported).
  String profileOf(DeviceModel device) => _supportedProfile(device);

  String _supportedProfile(DeviceModel device) {
    if (!ProductUiProfile.supportsVersion(device.uiProfileVersion)) {
      return ProductUiProfile.generic;
    }
    return ProductUiProfile.resolve(
      explicitProfile: device.uiProfile,
      productId: device.productId,
    );
  }
}

const productUiRegistry = ProductUiRegistry();
