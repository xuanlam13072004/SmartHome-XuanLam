import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../dashboard/widgets/home_hero_card.dart' show HomeSummary;
import '../ace_texts.dart';
import 'ace_orb.dart';
import 'ace_style.dart';

/// The empty chat: Ace greets the user by name and the hour, says that
/// "Ace" and "trợ lý" both work, shows how the home is doing (a tap asks
/// about it) and offers things to ask that fit the user's own devices.
class AceWelcome extends StatelessWidget {
  const AceWelcome({
    super.key,
    required this.greeting,
    required this.suggestions,
    required this.onPick,
    this.home,
    this.listening = false,
  });

  final String greeting;
  final List<AceSuggestion> suggestions;

  /// Sends the text as the user's message.
  final void Function(String text) onPick;

  /// How the home is doing; null while the devices load or when there are none.
  final HomeSummary? home;

  /// The microphone is open: the big Ace steps back behind the listening panel.
  final bool listening;

  static const String askHome = 'Nhà mình có gì cần chú ý không?';
  static const String askWhat = 'Ace làm được những gì?';

  @override
  Widget build(BuildContext context) {
    final muted = context.colorScheme.onSurfaceVariant;
    final summary = home;
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.mdLg, AppSpacing.lg, AppSpacing.mdLg, AppSpacing.lg),
      children: [
        Center(
          child: AnimatedOpacity(
            opacity: listening ? 0.3 : 1,
            duration: const Duration(milliseconds: 400),
            child: const AceOrb(size: 112),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Text(
          greeting,
          textAlign: TextAlign.center,
          style: context.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Mình là Ace, trợ lý nhà của bạn.\nGọi Ace hay trợ lý đều được nhé.',
          textAlign: TextAlign.center,
          style: context.textTheme.bodyMedium?.copyWith(color: muted, height: 1.5),
        ),
        if (summary != null) ...[
          const SizedBox(height: AppSpacing.smMd),
          Center(child: _HomePill(home: summary, onTap: () => onPick(askHome))),
        ],
        const SizedBox(height: AppSpacing.lg),
        Text('Gợi ý cho bạn', style: context.textTheme.labelLarge?.copyWith(color: muted)),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - AppSpacing.smMd) / 2;
            return Wrap(
              spacing: AppSpacing.smMd,
              runSpacing: AppSpacing.smMd,
              children: [
                for (final suggestion in suggestions)
                  SizedBox(
                    width: width,
                    child: _SuggestionCard(suggestion: suggestion, onTap: () => onPick(suggestion.text)),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.smMd),
        Center(
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AceStyle.ink(context)),
            onPressed: () => onPick(askWhat),
            icon: const Icon(LucideIcons.sparkles, size: 18),
            label: const Text(askWhat),
          ),
        ),
      ],
    );
  }
}

/// "Mọi thứ đều ổn · 6/6 thiết bị trực tuyến", or what needs a look.
class _HomePill extends StatelessWidget {
  const _HomePill({required this.home, required this.onTap});

  final HomeSummary home;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (Color dot, String text) = home.alarms > 0
        ? (const Color(0xFFE5484D), home.headline)
        : home.attention > 0
            ? (const Color(0xFFF5A623), home.headline)
            : home.offline > 0
                ? (const Color(0xFF8D9BA3), home.headline)
                : (const Color(0xFF2BB673), '${home.headline} · ${home.online}/${home.total} thiết bị trực tuyến');
    final ink = context.colorScheme.onSurface.withValues(alpha: 0.82);
    return Material(
      color: context.colorScheme.onSurface.withValues(alpha: 0.06),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.smMd, 7, AppSpacing.sm, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(color: ink, fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(LucideIcons.chevronRight, size: 14, color: ink),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({required this.suggestion, required this.onTap});

  final AceSuggestion suggestion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hue = AceStyle.hue(context, suggestion.hue);
    final radius = BorderRadius.circular(18);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.neu.surface,
        borderRadius: radius,
        boxShadow: AceStyle.raised(context),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.smMd + 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: hue.tint, shape: BoxShape.circle),
                    child: Icon(suggestion.icon, size: 18, color: hue.icon),
                  ),
                  const SizedBox(height: AppSpacing.smMd - 2),
                  Text(
                    suggestion.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500, height: 1.35),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
