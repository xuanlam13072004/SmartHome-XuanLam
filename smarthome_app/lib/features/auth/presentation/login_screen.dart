import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/utils/app_error_mapper.dart';
import '../../assistant/widgets/ace_orb.dart';
import '../auth_rules.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

/// Signing in, with Ace watching politely: it looks at the email being
/// typed, shuts its eyes for the password, thinks while the server answers,
/// droops at a mistake and smiles when the user is in.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  /// Shown when the server ended the last session on this phone.
  static const String expiredNote = 'Phiên đăng nhập đã kết thúc, có thể vì bạn đăng xuất '
      'ở thiết bị khác hoặc vừa đổi mật khẩu. Hãy đăng nhập lại.';

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> with AceSorryFlash {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _emailFocus = FocusNode(debugLabel: 'email');
  final _passwordFocus = FocusNode(debugLabel: 'password');
  bool _busy = false;
  bool _welcomed = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _fail(String reason) {
    flashSorry();
    setState(() => _error = reason);
  }

  void _typed(String _) {
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _login() async {
    if (_busy || _welcomed) return;
    final email = _email.text.trim();
    final password = _password.text;
    final problem = AuthRules.signInProblem(email: email, password: password);
    if (problem != null) {
      _fail(problem);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).login(email, password);
      if (mounted) setState(() => _welcomed = true);
    } catch (error) {
      if (mounted) _fail(AppErrorMapper.mapError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  AceMood get _mood {
    if (_welcomed) return AceMood.happy;
    if (_busy) return AceMood.thinking;
    if (aceSorry) return AceMood.sorry;
    return AceMood.idle;
  }

  @override
  Widget build(BuildContext context) {
    final expired = _error == null && ref.watch(authControllerProvider) == AuthState.expired;
    return AuthPage(
      children: [
        AuthAce(
          size: 96,
          mood: _mood,
          fields: [_emailFocus],
          secret: _passwordFocus,
          secretShown: !_hidden,
        ),
        const SizedBox(height: 28),
        Text(
          'Chào mừng trở lại',
          textAlign: TextAlign.center,
          style: context.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            color: AuthStyle.ink(context),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Đăng nhập để Ace chăm lo ngôi nhà của bạn',
          textAlign: TextAlign.center,
          style: context.textTheme.bodyLarge?.copyWith(fontSize: 15, height: 1.5, color: AuthStyle.muted(context)),
        ),
        if (expired) ...[
          const SizedBox(height: AppSpacing.lg),
          const AuthBanner.info(LoginScreen.expiredNote),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.lg),
          AuthBanner.error(_error!),
        ],
        const SizedBox(height: 28),
        AuthField(
          label: 'Email',
          icon: LucideIcons.mail,
          controller: _email,
          focusNode: _emailFocus,
          hint: 'ban@email.com',
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          maxLength: AuthRules.emailMax,
          onChanged: _typed,
        ),
        const SizedBox(height: 18),
        AuthField(
          label: 'Mật khẩu',
          icon: LucideIcons.lock,
          controller: _password,
          focusNode: _passwordFocus,
          hint: 'Ít nhất ${AuthRules.passwordMin} ký tự',
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          maxLength: AuthRules.passwordMax,
          onChanged: _typed,
          onSubmitted: (_) => _login(),
          hidden: _hidden,
          onToggleHidden: () => setState(() => _hidden = !_hidden),
        ),
        const SizedBox(height: 28),
        AuthButton(
          label: _welcomed
              ? 'Chào mừng về nhà!'
              : _busy
                  ? 'Đang đăng nhập…'
                  : 'Đăng nhập',
          busy: _busy,
          onPressed: _busy || _welcomed ? null : _login,
        ),
        const SizedBox(height: AppSpacing.smMd),
        AuthSwitchLink(
          question: 'Chưa có tài khoản?',
          action: 'Đăng ký',
          onPressed: () => context.push(AppRoutes.register),
        ),
      ],
    );
  }
}
