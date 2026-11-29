import 'package:flutter/material.dart';

import '../../../domain/models/device_model.dart';
import '../../products/widgets/product_card.dart';
import '../camera_labels.dart';
import '../presentation/camera_viewer_panel.dart';

/// Camera: what its card on Tổng quan and in a room shows.
ProductCardData cameraCardData(DeviceModel device) {
  final state = '${device.cameraValue('camera_state')}';
  return ProductCardData(
    scene: CameraScene(recording: '${device.cameraValue('recording_state')}' == 'recording'),
    icon: device.cameraHasImage ? Icons.videocam_rounded : Icons.videocam_off_rounded,
    eyebrow: 'CAMERA',
    status: device.cameraStateLabel,
    tone: switch (state) {
      'streaming' => ProductTone.active,
      'unavailable' || 'offline' || 'fault' => ProductTone.attention,
      _ => ProductTone.calm,
    },
    facts: [device.recordingStateLabel, device.storageShort],
  );
}

/// Camera page: the video and its timeline are the page (no hero, no
/// Hub–Node panel, no diagnostics; a camera never joins Hub–Node).
class SecurityCameraProductDetail extends StatelessWidget {
  const SecurityCameraProductDetail({super.key, required this.device});

  final DeviceModel device;

  @override
  Widget build(BuildContext context) => CameraViewerPanel(device: device);
}
