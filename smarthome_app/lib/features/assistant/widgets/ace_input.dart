import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import 'ace_orb.dart';
import 'ace_style.dart';

/// Where the user types: a rounded field whose round button is the
/// microphone while the field is empty and the send button once there is
/// text.
class AceInputBar extends StatelessWidget {
  const AceInputBar({
    super.key,
    required this.controller,
    required this.busy,
    required this.onSend,
    required this.onMic,
  });

  final TextEditingController controller;

  /// Waiting for Ace: nothing can be sent.
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback onMic;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.smMd),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AceStyle.bubble(context),
          borderRadius: BorderRadius.circular(28),
          boxShadow: AceStyle.lift(context),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.mdLg, 6, 6, 6),
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final typed = value.text.trim().isNotEmpty;
              return Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      enabled: !busy,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      decoration: const InputDecoration(
                        hintText: 'Nhắn cho Ace…',
                        counterText: '',
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                    child: typed
                        ? _RoundButton(
                            key: const ValueKey('send'),
                            tooltip: 'Gửi',
                            icon: Icons.arrow_upward_rounded,
                            onPressed: busy ? null : onSend,
                          )
                        : _RoundButton(
                            key: const ValueKey('mic'),
                            tooltip: 'Nói với Ace',
                            icon: LucideIcons.mic,
                            onPressed: busy ? null : onMic,
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.tooltip, required this.icon, required this.onPressed});

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton.filled(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: AceStyle.button,
        foregroundColor: Colors.white,
        disabledBackgroundColor: context.colorScheme.onSurface.withValues(alpha: 0.12),
        fixedSize: const Size(44, 44),
      ),
      icon: Icon(icon, size: 20),
    );
  }
}

/// While the microphone is open: Ace listening (swelling with the voice),
/// the voice's level, the time used of [limit], and "Hủy" / "Gửi câu nói".
class AceListeningPanel extends StatelessWidget {
  const AceListeningPanel({
    super.key,
    required this.elapsed,
    required this.limit,
    required this.levels,
    required this.onCancel,
    required this.onSend,
  });

  final Duration elapsed;
  final Duration limit;

  /// Loudness of the microphone (0..1).
  final Stream<double> levels;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  static String _clock(Duration value) => '0:${value.inSeconds.clamp(0, 59).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final muted = context.colorScheme.onSurfaceVariant;
    final used = limit.inMilliseconds == 0 ? 0.0 : elapsed.inMilliseconds / limit.inMilliseconds;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.smMd - 2, 0, AppSpacing.smMd - 2, AppSpacing.smMd),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AceStyle.bubble(context),
          borderRadius: BorderRadius.circular(28),
          boxShadow: AceStyle.lift(context),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.mdLg, AppSpacing.mdLg, AppSpacing.mdLg, AppSpacing.smMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AceOrb(size: 72, mood: AceMood.listening, level: levels),
              const SizedBox(height: AppSpacing.md),
              Semantics(
                liveRegion: true,
                child: Text(
                  'Đang nghe…',
                  style: context.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _LevelBars(levels: levels),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Text(_clock(elapsed), style: context.textTheme.bodySmall?.copyWith(color: muted)),
                  const SizedBox(width: AppSpacing.smMd),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: used.clamp(0.0, 1.0),
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(2),
                      color: AceStyle.ink(context),
                      backgroundColor: context.colorScheme.onSurface.withValues(alpha: 0.1),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.smMd),
                  Text(_clock(limit), style: context.textTheme.bodySmall?.copyWith(color: muted)),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextButton.icon(
                      onPressed: onCancel,
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: const StadiumBorder(),
                        foregroundColor: context.colorScheme.onSurface,
                        backgroundColor: context.colorScheme.onSurface.withValues(alpha: 0.07),
                      ),
                      icon: const Icon(LucideIcons.x, size: 18),
                      label: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.smMd),
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      onPressed: onSend,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: const StadiumBorder(),
                        backgroundColor: AceStyle.button,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                      label: const Text('Gửi câu nói'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Nói xong thì bấm Gửi · tối đa ${limit.inSeconds} giây',
                textAlign: TextAlign.center,
                style: context.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bars that rise and fall with the voice.
class _LevelBars extends StatefulWidget {
  const _LevelBars({required this.levels});

  final Stream<double> levels;

  @override
  State<_LevelBars> createState() => _LevelBarsState();
}

class _LevelBarsState extends State<_LevelBars> {
  static const List<double> _shape = [0.35, 0.6, 0.85, 0.5, 1, 0.7, 0.95, 0.55, 0.8, 0.45, 0.3];
  StreamSubscription<double>? _subscription;
  double _level = 0;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_LevelBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.levels != widget.levels) _listen();
  }

  void _listen() {
    final previous = _subscription;
    _subscription = widget.levels.listen((value) {
      if (mounted) setState(() => _level = value.isNaN ? 0.0 : value.clamp(0.0, 1.0));
    });
    if (previous != null) unawaited(previous.cancel());
  }

  @override
  void dispose() {
    final subscription = _subscription;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = AceStyle.ink(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: 26,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < _shape.length; index++)
              Padding(
                padding: EdgeInsets.only(left: index == 0 ? 0 : 4),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 4,
                  height: 4 + 22 * _shape[index] * (0.15 + 0.85 * _level),
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
