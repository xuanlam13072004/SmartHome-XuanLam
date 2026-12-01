import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/core.dart';
import '../../../core/widgets/widgets.dart';
import '../../../domain/models/device_topology.dart';

/// Names of the account's devices by mac, so the network panel can say
/// "Kết nối qua Cửa chính" instead of a code. The device page puts it above
/// the product view.
class DeviceNames extends InheritedWidget {
  const DeviceNames({super.key, required this.byMac, required super.child});

  final Map<String, String> byMac;

  static String? nameOf(BuildContext context, String? mac) =>
      mac == null ? null : context.dependOnInheritedWidgetOfExactType<DeviceNames>()?.byMac[mac];

  @override
  bool updateShouldNotify(DeviceNames oldWidget) => !mapEquals(oldWidget.byMac, byMac);
}

/// How a device reaches the server, in plain words: the central device
/// (hub) that others connect through, through which device, or directly
/// while a new central device is chosen. No codes, ranks or network ids.
class DeviceTopologyPanel extends StatelessWidget {
  const DeviceTopologyPanel({
    super.key,
    required this.topology,
    this.hubName,
  });

  final DeviceTopology topology;

  /// The central device's name; looked up in [DeviceNames] when not given.
  final String? hubName;

  @override
  Widget build(BuildContext context) {
    final (headline, detail) = explain(topology, hubName ?? DeviceNames.nameOf(context, topology.activeHubMac));
    return NeuCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const NeuIconBox(
                icon: Icons.account_tree_rounded,
                size: 44,
                iconSize: 22,
                isActive: true,
                borderRadius: AppRadius.md,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kết nối mạng',
                      style: context.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      topology.stateLabel,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: context.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  topology.usesDirectFallback
                      ? Icons.cloud_done_rounded
                      : topology.isHub
                          ? Icons.hub_rounded
                          : Icons.device_hub_rounded,
                  size: 19,
                  color: topology.isOptimizing || topology.usesDirectFallback
                      ? context.colorScheme.secondary
                      : context.colorScheme.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        headline,
                        style: context.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: context.textTheme.bodySmall?.copyWith(height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// What the panel says: a headline and one sentence. [hub] is the central
  /// device's name, when known.
  static (String, String) explain(DeviceTopology topology, String? hub) {
    if (topology.transportMode == DeviceTransportMode.offline) {
      return (
        'Thiết bị đang ngoại tuyến',
        'Khi thiết bị có điện và mạng trở lại, nó sẽ tự kết nối lại.',
      );
    }
    if (topology.usesDirectFallback || topology.isOptimizing) {
      return (
        'Đang kết nối thẳng tới máy chủ',
        'Thiết bị vẫn hoạt động bình thường trong lúc hệ thống chọn thiết bị trung tâm phù hợp.',
      );
    }
    if (topology.isHub) {
      return (
        'Đang là thiết bị trung tâm',
        'Các thiết bị khác ở gần gửi dữ liệu qua thiết bị này. Nếu nó mất kết nối, '
            'một thiết bị khác sẽ tự nhận thay.',
      );
    }
    final through = hub ?? 'thiết bị trung tâm';
    return (
      'Kết nối qua $through',
      hub == null
          ? 'Dữ liệu của thiết bị đi qua thiết bị trung tâm của nhà bạn.'
          : 'Dữ liệu của thiết bị đi qua $hub, thiết bị trung tâm của nhà bạn.',
    );
  }
}
