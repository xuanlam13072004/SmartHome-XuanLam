import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../data/assistant_models.dart';
import 'ace_orb.dart';
import 'ace_style.dart';

/// The icon and colour of a command's device.
typedef ActionLook = ({IconData icon, Color hue});

/// One message of the conversation. The user's are teal on the right; Ace's
/// are light cards on the left, with Ace beside the first of its turn, the
/// commands of the turn as cards with their status (and a confirm button for
/// those waiting), the choices of a question back, and "Nghe" to read it
/// aloud.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.fromUser,
    required this.text,
    this.actions = const [],
    this.options = const [],
    this.error = false,
    this.spoken = false,
    this.working = false,
    this.onConfirm,
    this.onOption,
    this.footer,
    this.speaking = false,
    this.onSpeak,
    this.avatar,
    this.lookOf,
  });

  final bool fromUser;
  final String text;
  final List<AssistantAction> actions;
  final List<String> options;
  final bool error;

  /// The user's message was spoken (shown with a microphone).
  final bool spoken;

  /// The user's spoken message is still being heard (dots instead of text).
  final bool working;
  final void Function(AssistantAction action)? onConfirm;
  final void Function(String option)? onOption;
  final Widget? footer;

  /// This message is being read aloud.
  final bool speaking;

  /// Read it aloud, or stop; null: no "Nghe" button (the user's own messages).
  final VoidCallback? onSpeak;

  /// Ace beside the first message of its turn; null leaves the place empty.
  final Widget? avatar;

  /// The icon and colour of a command's device.
  final ActionLook Function(AssistantAction action)? lookOf;

  @override
  Widget build(BuildContext context) => fromUser ? _user(context) : _ace(context);

  Widget _user(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(left: 40, bottom: AppSpacing.smMd),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: AceStyle.user,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(6),
              ),
              boxShadow: [BoxShadow(color: Color(0x40006E62), blurRadius: 16, offset: Offset(0, 6))],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (spoken)
                    const Padding(
                      padding: EdgeInsets.only(top: 2, right: AppSpacing.sm),
                      child: Icon(LucideIcons.mic, size: 15, color: Color(0xD9FFFFFF), semanticLabel: 'Nói bằng giọng nói'),
                    ),
                  Flexible(
                    child: working
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 7),
                            child: AceDots(color: Colors.white),
                          )
                        : Text(
                            text,
                            style: context.textTheme.bodyLarge?.copyWith(color: Colors.white, height: 1.45),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _ace(BuildContext context) {
    final scheme = context.colorScheme;
    final foreground = error ? scheme.onErrorContainer : scheme.onSurface;
    final textStyle = context.textTheme.bodyLarge?.copyWith(color: foreground, height: 1.45);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 30, height: 30, child: avatar == null ? null : Center(child: avatar)),
          const SizedBox(width: AppSpacing.smMd - 2),
          Flexible(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: error ? scheme.errorContainer : AceStyle.bubble(context),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(6),
                  topRight: Radius.circular(20),
                  bottomLeft: Radius.circular(20),
                  bottomRight: Radius.circular(20),
                ),
                boxShadow: AceStyle.lift(context),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (error)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 3, right: AppSpacing.sm),
                            child: Icon(LucideIcons.alertTriangle, size: 16, color: foreground),
                          ),
                          Flexible(child: Text(text, style: textStyle)),
                        ],
                      )
                    else if (text.isNotEmpty)
                      Text(text, style: textStyle),
                    for (final action in actions)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: _ActionCard(
                          action: action,
                          onConfirm: onConfirm,
                          look: lookOf?.call(action) ?? (icon: LucideIcons.box, hue: AceStyle.button),
                        ),
                      ),
                    if (options.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.smMd - 2),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final option in options)
                            OutlinedButton(
                              onPressed: onOption == null ? null : () => onOption!(option),
                              style: OutlinedButton.styleFrom(
                                shape: const StadiumBorder(),
                                foregroundColor: AceStyle.ink(context),
                                side: BorderSide(color: AceStyle.ink(context).withValues(alpha: 0.4), width: 1.5),
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                              ),
                              child: Text(option),
                            ),
                        ],
                      ),
                    ],
                    if (footer != null) ...[const SizedBox(height: AppSpacing.smMd - 2), footer!],
                    if (onSpeak != null && text.isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: _SpeakButton(speaking: speaking, onPressed: onSpeak!),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ace while it works out an answer: thinking, with dots.
class AceThinking extends StatelessWidget {
  const AceThinking({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
      child: Row(
        children: [
          const SizedBox(width: 30, height: 30, child: Center(child: AceOrb(size: 28, mood: AceMood.thinking))),
          const SizedBox(width: AppSpacing.smMd - 2),
          Flexible(
            child: Semantics(
              liveRegion: true,
              label: 'Ace đang nghĩ',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AceStyle.bubble(context),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(6),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(18),
                  ),
                  boxShadow: AceStyle.lift(context),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Ace đang nghĩ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textTheme.bodyMedium?.copyWith(color: context.colorScheme.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        AceDots(color: AceStyle.ink(context)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A command of the turn: its device, what it does, and where it stands
/// (beside the words when there is room, under them otherwise).
class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.action, required this.onConfirm, required this.look});

  final AssistantAction action;
  final void Function(AssistantAction action)? onConfirm;
  final ActionLook look;

  @override
  Widget build(BuildContext context) {
    final hue = AceStyle.hue(context, look.hue);
    final failed = action.status == 'failed' || action.status == 'refused';
    final reason = action.reason;
    final detail = failed && reason != null && reason.isNotEmpty ? '${action.target} · $reason' : action.target;
    return DecoratedBox(
      decoration: BoxDecoration(color: AceStyle.well(context), borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.smMd - 2),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: hue.tint, shape: BoxShape.circle),
              child: Icon(look.icon, size: 17, color: hue.icon),
            ),
            const SizedBox(width: AppSpacing.smMd - 2),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        action.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (detail.isNotEmpty)
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                  AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: _status(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(BuildContext context) {
    if (action.pending && onConfirm != null) {
      return FilledButton(
        key: const ValueKey('confirm'),
        onPressed: () => onConfirm!(action),
        style: FilledButton.styleFrom(
          backgroundColor: AceStyle.button,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
        child: Text(action.needsPin
            ? 'Nhập mã PIN'
            : action.needsPassword
                ? 'Nhập mật khẩu'
                : 'Xác nhận'),
      );
    }
    return switch (action.status) {
      'sent' => const _StatusPill(key: ValueKey('sent'), kind: _Status.good, icon: LucideIcons.check, text: 'Đã gửi'),
      'done' => const _StatusPill(key: ValueKey('done'), kind: _Status.good, icon: LucideIcons.check, text: 'Xong'),
      'pending' => const _StatusPill(key: ValueKey('pending'), kind: _Status.wait, icon: LucideIcons.hourglass, text: 'Chờ xác nhận'),
      'running' => const _StatusPill(key: ValueKey('running'), kind: _Status.wait, text: 'Đang chạy…'),
      'refused' => const _StatusPill(key: ValueKey('refused'), kind: _Status.bad, icon: LucideIcons.lock, text: 'Bị từ chối'),
      _ => const _StatusPill(key: ValueKey('failed'), kind: _Status.bad, icon: LucideIcons.xCircle, text: 'Không được'),
    };
  }
}

enum _Status { good, wait, bad }

/// Where a command stands, in words with an icon (a spinner while running).
class _StatusPill extends StatelessWidget {
  const _StatusPill({super.key, required this.kind, required this.text, this.icon});

  final _Status kind;
  final String text;

  /// Null: a spinner.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final (Color background, Color foreground) = switch (kind) {
      _Status.good => dark ? (const Color(0x293DD08A), const Color(0xFF7FE0AE)) : (const Color(0xFFE3F4EA), const Color(0xFF1E7A45)),
      _Status.wait => dark ? (const Color(0x29F5A623), const Color(0xFFF7C46B)) : (const Color(0xFFFFF1DC), const Color(0xFF9A5B00)),
      _Status.bad => dark ? (const Color(0x29FF7878), const Color(0xFFFF9C9C)) : (const Color(0xFFFDE7E7), const Color(0xFFB3261E)),
    };
    final glyph = icon;
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (glyph == null)
            SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2, color: foreground))
          else
            Icon(glyph, size: 14, color: foreground),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelMedium?.copyWith(color: foreground, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Nghe" to read the message aloud; while it is read, moving bars and
/// "Đang đọc" (a tap stops it).
class _SpeakButton extends StatelessWidget {
  const _SpeakButton({required this.speaking, required this.onPressed});

  final bool speaking;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ink = AceStyle.ink(context);
    if (speaking) {
      return Tooltip(
        message: 'Dừng đọc',
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: ink,
            backgroundColor: ink.withValues(alpha: 0.12),
            shape: const StadiumBorder(),
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [_Equalizer(color: ink), const SizedBox(width: 7), const Text('Đang đọc')],
          ),
        ),
      );
    }
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: context.colorScheme.onSurfaceVariant,
        shape: const StadiumBorder(),
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      icon: const Icon(LucideIcons.volume2, size: 16),
      label: const Text('Nghe'),
    );
  }
}

/// Three bars rising and falling while a message is read aloud.
class _Equalizer extends StatefulWidget {
  const _Equalizer({required this.color});

  final Color color;

  @override
  State<_Equalizer> createState() => _EqualizerState();
}

class _EqualizerState extends State<_Equalizer> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: 12,
        child: AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var bar = 0; bar < 3; bar++)
                Padding(
                  padding: EdgeInsets.only(left: bar == 0 ? 0 : 2),
                  child: Container(
                    width: 3,
                    height: 12 * (0.35 + 0.65 * (0.5 + 0.5 * _wave(bar))),
                    decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  double _wave(int bar) {
    final phase = (_motion.value + bar / 4) % 1;
    return phase < 0.5 ? phase * 4 - 1 : 3 - phase * 4;
  }
}
