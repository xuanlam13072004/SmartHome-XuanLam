import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/utils/app_error_mapper.dart';
import '../../assistant/widgets/ace_orb.dart';
import '../../assistant/widgets/ace_style.dart';
import '../auth_rules.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

/// Creating an account: a name, an email and a password of at least eight
/// characters, with Ace beside the title watching as on the sign-in screen.
/// Done, it says so and goes back to sign in.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  /// Said on the sign-in screen once the account exists.
  static const String doneNote = 'Tạo tài khoản xong! Mời bạn đăng nhập.';

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> with AceSorryFlash {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'name');
  final _emailFocus = FocusNode(debugLabel: 'email');
  final _passwordFocus = FocusNode(debugLabel: 'password');
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _nameFocus.dispose();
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

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.auth);
    }
  }

  Future<void> _register() async {
    if (_busy) return;
    final name = _name.text.trim();
    final email = _email.text.trim();
    final password = _password.text;
    final problem = AuthRules.signUpProblem(name: name, email: email, password: password);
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
      await ref.read(authControllerProvider.notifier).register(email, password, name);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(RegisterScreen.doneNote)));
      _back();
    } catch (error) {
      if (mounted) _fail(AppErrorMapper.mapError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      top: true,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: _BackButton(onPressed: _back),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            AuthAce(
              size: 64,
              mood: _busy
                  ? AceMood.thinking
                  : aceSorry
                      ? AceMood.sorry
                      : AceMood.idle,
              fields: [_nameFocus, _emailFocus],
              secret: _passwordFocus,
              secretShown: !_hidden,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tạo tài khoản',
                    style: context.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: AuthStyle.ink(context),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Chỉ cần tên, email và mật khẩu.',
                    style: context.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      height: 1.45,
                      color: AuthStyle.muted(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 22),
          AuthBanner.error(_error!),
        ],
        const SizedBox(height: 26),
        AuthField(
          label: 'Họ và tên',
          icon: LucideIcons.user,
          controller: _name,
          focusNode: _nameFocus,
          hint: 'Nguyễn Văn An',
          keyboardType: TextInputType.name,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          maxLength: AuthRules.nameMax,
          onChanged: _typed,
        ),
        const SizedBox(height: 18),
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
          hint: 'Tạo mật khẩu',
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.newPassword],
          maxLength: AuthRules.passwordMax,
          onChanged: _typed,
          onSubmitted: (_) => _register(),
          hidden: _hidden,
          onToggleHidden: () => setState(() => _hidden = !_hidden),
        ),
        const SizedBox(height: AppSpacing.sm),
        _PasswordLength(controller: _password),
        const SizedBox(height: 26),
        AuthButton(
          label: _busy ? 'Đang tạo tài khoản…' : 'Tạo tài khoản',
          busy: _busy,
          onPressed: _busy ? null : _register,
        ),
        const SizedBox(height: AppSpacing.smMd),
        AuthSwitchLink(question: 'Đã có tài khoản?', action: 'Đăng nhập', onPressed: _back),
      ],
    );
  }
}

/// "Ít nhất 8 ký tự", turning green with a tick once the password is long enough.
class _PasswordLength extends StatelessWidget {
  const _PasswordLength({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final enough = value.text.length >= AuthRules.passwordMin;
        final color = enough ? AuthStyle.good(context) : AuthStyle.muted(context);
        return Padding(
          padding: const EdgeInsets.only(left: AppSpacing.xs),
          child: Row(
            children: [
              Icon(enough ? LucideIcons.check : LucideIcons.circle, size: 15, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  enough ? 'Mật khẩu đủ dài' : 'Ít nhất ${AuthRules.passwordMin} ký tự',
                  style: context.textTheme.bodyMedium?.copyWith(fontSize: 13, color: color),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A raised square with an arrow, back to sign in.
class _BackButton extends StatelessWidget {
  const _BackButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.neu.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: AceStyle.raised(context),
      ),
      child: IconButton(
        onPressed: onPressed,
        tooltip: 'Quay lại đăng nhập',
        icon: Icon(LucideIcons.arrowLeft, size: 20, color: AuthStyle.ink(context)),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}
