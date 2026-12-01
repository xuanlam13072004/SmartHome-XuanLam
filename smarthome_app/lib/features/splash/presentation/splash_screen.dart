import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/core.dart';
import '../../assistant/widgets/ace_orb.dart';
import '../../assistant/widgets/ace_style.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/widgets/auth_widgets.dart';

/// Opening the app: Ace rises and wakes up (its eyes open), its name and
/// "Ngôi nhà biết lắng nghe" appear, while the saved session is checked.
/// Shown at once, without motion, when the system asks for less motion.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  static const String tagline = 'Ngôi nhà biết lắng nghe';
  static const String opening = 'Đang mở nhà của bạn…';

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Brief delay to let the splash screen render
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;
      try {
        await ref.read(authControllerProvider.notifier).checkAuth();
      } catch (_) {
        // If token check fails, go to unauthenticated
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _intro.value = 1;
    } else if (_intro.isDismissed) {
      unawaited(_intro.forward());
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  static const Curve _rise = Interval(0, 0.69, curve: Cubic(0.2, 0.8, 0.2, 1));
  static const Curve _name = Interval(0.31, 0.81, curve: Curves.easeOut);
  static const Curve _rest = Interval(0.5, 1, curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final muted = AuthStyle.muted(context);
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _intro,
          builder: (context, _) {
            final t = _intro.value;
            final rise = _rise.transform(t);
            final rest = _rest.transform(t);
            return Column(
              children: [
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      clipBehavior: Clip.none,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: rise,
                            child: Transform.scale(
                              scale: 0.6 + 0.4 * rise,
                              // Asleep until it has risen, then it opens its eyes.
                              child: AceOrb(size: 132, gaze: t < 0.55 ? AceGaze.closed : AceGaze.ahead),
                            ),
                          ),
                          const SizedBox(height: 40),
                          _FadeUp(
                            value: _name.transform(t),
                            child: Text(
                              'Ace',
                              style: context.textTheme.headlineLarge?.copyWith(
                                fontSize: 46,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.5,
                                height: 1,
                                color: AuthStyle.ink(context),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.smMd),
                          _FadeUp(
                            value: rest,
                            child: Text(
                              SplashScreen.tagline,
                              textAlign: TextAlign.center,
                              style: context.textTheme.bodyLarge?.copyWith(fontSize: 16, color: muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                _FadeUp(
                  value: rest,
                  child: Column(
                    children: [
                      AceDots(color: AuthStyle.focus(context), size: 7),
                      const SizedBox(height: AppSpacing.smMd),
                      Text(
                        SplashScreen.opening,
                        style: context.textTheme.bodySmall?.copyWith(fontSize: 13, color: muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// [child] fading in as [value] goes from 0 to 1, rising a little.
class _FadeUp extends StatelessWidget {
  const _FadeUp({required this.value, required this.child});

  final double value;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: value,
      child: Transform.translate(offset: Offset(0, 8 * (1 - value)), child: child),
    );
  }
}
