import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../../core/network/websocket_client.dart';
import '../../../core/utils/app_error_mapper.dart';
import '../../../core/widgets/widgets.dart';
import '../../../domain/models/device_model.dart';
import '../../products/product_ui_registry.dart';
import '../../rooms/providers/rooms_providers.dart';
import '../../rooms/room_insights.dart';
import '../providers/devices_provider.dart';
import '../providers/realtime_provider.dart';
import '../widgets/home_hero_card.dart';
import 'capability_actions.dart';
import 'qr_scanner_screen.dart';

/// Room chip selected on "Tổng quan": null = all devices.
final _roomFilterProvider = StateProvider.autoDispose<String?>((ref) => null);

/// Filter value of the "Chưa xếp phòng" chip (room ids are UUIDs).
const _unassignedFilter = 'unassigned';

/// Tổng quan: a greeting, the home card (weather and how the home is doing),
/// then the devices, filtered by room.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devicesAsync = ref.watch(devicesProvider);
    // Initialize WebSocket lifecycle (connects when authenticated)
    ref.watch(webSocketLifecycleProvider);
    final rooms = ref.watch(roomsProvider).valueOrNull?.rooms ?? const [];
    final allDevices = devicesAsync.valueOrNull;
    final groups = RoomGroups(rooms, allDevices ?? const []);
    var filter = ref.watch(_roomFilterProvider);
    // A chip whose room is gone (or the last unassigned device moved) shows all.
    if (filter == _unassignedFilter ? groups.unassigned.isEmpty : filter != null && !groups.byRoom.containsKey(filter)) {
      filter = null;
    }
    List<DeviceModel> visible(List<DeviceModel> devices) => switch (filter) {
          null => devices,
          _unassignedFilter => groups.unassigned,
          final String roomId => groups.of(roomId),
        };
    final showRooms = rooms.isNotEmpty && (allDevices?.isNotEmpty ?? false);

    return Scaffold(
      backgroundColor: context.colorScheme.surface,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            // Soft blue and pink corners; dark tints in dark mode.
            colors: context.isDark
                ? [const Color(0xFF1A2030), context.colorScheme.surface, const Color(0xFF241D28)]
                : [const Color(0xFFF0F4FF), context.colorScheme.surface, const Color(0xFFFFF0F5)],
            stops: const [0.0, 0.5, 1.0],
          ),
        ),
        // The content stays below the status bar; at the bottom it scrolls
        // behind the floating tab bar.
        child: SafeArea(
          bottom: false,
          // Pull down to load the devices and rooms again.
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(roomsProvider);
              ref.invalidate(devicesProvider);
              try {
                await ref.read(devicesProvider.future);
              } catch (_) {
                // The list shows why, with "Thử lại".
              }
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, AppSpacing.smMd, AppSpacing.md, AppSpacing.smMd),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _greeting(),
                            style: context.textTheme.titleSmall?.copyWith(
                              fontSize: 15,
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const _ConnectionChip(),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    child: HomeHeroCard(devices: allDevices),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _DevicesHeader(
                    count: allDevices?.length,
                    onAdd: () => _addDevice(context),
                  ),
                ),
                if (showRooms)
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 48,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        children: [
                          for (final chip in [
                            (null, 'Tất cả'),
                            for (final room in rooms)
                              (room.id, '${room.name} · ${groups.of(room.id).length}'),
                            if (groups.unassigned.isNotEmpty)
                              (_unassignedFilter, 'Chưa xếp phòng · ${groups.unassigned.length}'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: AppSpacing.sm),
                              child: NeuChip(
                                label: chip.$2,
                                isSelected: filter == chip.$1,
                                onSelected: (_) => ref
                                    .read(_roomFilterProvider.notifier)
                                    .state = chip.$1,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (showRooms)
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.smMd),
                  ),
                devicesAsync.when(
                  loading: () => const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(AppSpacing.xl),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                  // Also loads again by itself once the connection is back.
                  error: (err, stack) => SliverToBoxAdapter(
                    child: EmptyState(
                      icon: LucideIcons.wifiOff,
                      title: 'Chưa tải được danh sách thiết bị',
                      description: AppErrorMapper.mapError(err),
                      actionText: devicesAsync.isLoading ? 'Đang tải lại…' : 'Thử lại',
                      onActionTap: () => ref.invalidate(devicesProvider),
                    ),
                  ),
                  data: (all) {
                    if (all.isEmpty) {
                      return SliverToBoxAdapter(
                        child: _EmptyDevices(onAdd: () => _addDevice(context)),
                      );
                    }
                    final devices = visible(all);
                    if (devices.isEmpty) {
                      return SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.xl),
                          child: Text(
                            'Phòng này chưa có thiết bị nào',
                            textAlign: TextAlign.center,
                            style: context.textTheme.bodyMedium?.copyWith(color: context.colorScheme.onSurfaceVariant),
                          ),
                        ),
                      );
                    }
                    return _DeviceGrid(devices: devices, filter: filter);
                  },
                ),
                // Lets the last cards scroll clear of the floating tab bar: in the
                // tabs the bottom padding is the bar's height (Scaffold.extendBody).
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.paddingOf(context).bottom + AppSpacing.md,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Lời chào theo thời gian trong ngày.
  static String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 6) return 'Khuya rồi';
    if (hour < 12) return 'Chào buổi sáng';
    if (hour < 18) return 'Chào buổi chiều';
    return 'Chào buổi tối';
  }
}

/// "+ Thêm" and the empty state: scan the QR label of a new device.
Future<void> _addDevice(BuildContext context) async {
  final claimed = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute<bool>(builder: (context) => const QRScannerScreen()),
  );
  if (claimed == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã thêm thiết bị thành công')),
    );
  }
}

/// "Thiết bị 5" and the button that adds one.
class _DevicesHeader extends StatelessWidget {
  const _DevicesHeader({required this.count, required this.onAdd});

  /// Null while the devices load.
  final int? count;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final primary = context.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.mdLg, AppSpacing.md, AppSpacing.smMd),
      child: Row(
        children: [
          Text(
            'Thiết bị',
            style: context.textTheme.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (count != null) ...[
            const SizedBox(width: 7),
            Text(
              '$count',
              style: context.textTheme.labelLarge?.copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ],
          const Spacer(),
          Semantics(
            button: true,
            label: 'Thêm thiết bị',
            onTap: onAdd,
            excludeSemantics: true,
            child: NeuButton(
              onPressed: onAdd,
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              depth: NeuDepth.raisedSubtle,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.plus, size: 18, color: primary),
                  const SizedBox(width: AppSpacing.xs),
                  Text('Thêm', style: TextStyle(color: primary, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// No device yet: what to do first.
class _EmptyDevices extends StatelessWidget {
  const _EmptyDevices({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final muted = context.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, 0),
      child: Column(
        children: [
          Icon(LucideIcons.qrCode, size: 56, color: muted.withValues(alpha: 0.45)),
          const SizedBox(height: AppSpacing.md),
          Text('Chưa có thiết bị nào', style: context.textTheme.titleMedium?.copyWith(color: muted)),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Quét mã QR trên thiết bị để kết nối thiết bị đầu tiên',
            textAlign: TextAlign.center,
            style: context.textTheme.bodySmall?.copyWith(color: muted.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: AppSpacing.lg),
          NeuButton.text('Thêm thiết bị', onPressed: onAdd),
        ],
      ),
    );
  }
}

/// Shown only while the realtime connection is not up.
class _ConnectionChip extends ConsumerWidget {
  const _ConnectionChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The stream reports changes only: until the first one, ask the client.
    final status = ref.watch(connectionStatusProvider).valueOrNull ??
        ref.watch(webSocketClientProvider).currentStatus;
    if (status == ConnectionStatus.connected) return const SizedBox.shrink();
    final lost = status == ConnectionStatus.disconnected || status == ConnectionStatus.error;
    final color = lost ? context.colorScheme.error : context.neu.warningColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(lost ? LucideIcons.wifiOff : LucideIcons.loader, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            lost ? 'Mất kết nối' : 'Đang kết nối…',
            style: context.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// The device cards. When the grid first shows, or the room chip changes,
/// they rise into place one after another; cards built later (scrolling, a
/// device just added) are simply there.
class _DeviceGrid extends ConsumerStatefulWidget {
  const _DeviceGrid({required this.devices, required this.filter});

  final List<DeviceModel> devices;

  /// The room chip shown: another one plays the entrance again.
  final String? filter;

  @override
  ConsumerState<_DeviceGrid> createState() => _DeviceGridState();
}

class _DeviceGridState extends ConsumerState<_DeviceGrid> {
  /// True until the end of the frame that lays the cards out first.
  bool _entrance = true;

  @override
  void initState() {
    super.initState();
    _endEntranceAfterThisFrame();
  }

  @override
  void didUpdateWidget(_DeviceGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filter != oldWidget.filter) {
      _entrance = true;
      _endEntranceAfterThisFrame();
    }
  }

  void _endEntranceAfterThisFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _entrance = false);

  @override
  Widget build(BuildContext context) {
    final motion = !MediaQuery.disableAnimationsOf(context);
    final devices = widget.devices;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 288,
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          mainAxisExtent: 230,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final device = devices[index];
            return _Appear(
              // Another chip builds new cards, which rise in again.
              key: ValueKey((widget.filter, device.mac)),
              delay: motion && _entrance ? Duration(milliseconds: 70 * math.min(index, 6)) : null,
              child: productUiRegistry.buildMiniCard(
                context,
                device: device,
                onTap: () => context.push('/device/${device.mac}'),
                onCapabilityChanged: (capability, value) =>
                    applyCapabilityChange(context, ref, device, capability, value),
              ),
            );
          },
          childCount: devices.length,
        ),
      ),
    );
  }
}

/// A card rising into place after [delay]; without one it is simply there.
class _Appear extends StatefulWidget {
  const _Appear({super.key, required this.delay, required this.child});

  /// Read when the card is first built: a rebuild never restarts it.
  final Duration? delay;
  final Widget child;

  @override
  State<_Appear> createState() => _AppearState();
}

class _AppearState extends State<_Appear> with SingleTickerProviderStateMixin {
  static const _rise = Duration(milliseconds: 320);

  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    final delay = widget.delay ?? Duration.zero;
    final total = delay + _rise;
    _controller = AnimationController(vsync: this, duration: total, value: widget.delay == null ? 1.0 : 0.0);
    final curve = CurveTween(
      curve: Interval(delay.inMilliseconds / total.inMilliseconds, 1, curve: Curves.easeOutCubic),
    );
    _opacity = _controller.drive(curve);
    _offset = _controller.drive(Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).chain(curve));
    if (widget.delay != null) _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _opacity,
        child: SlideTransition(position: _offset, child: widget.child),
      );
}
