import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../assistant/widgets/ace_orb.dart';
import '../../assistant/widgets/ace_style.dart';

/// Colours of the sign-in and sign-up screens, for light and dark themes.
abstract final class AuthStyle {
  /// Text of the page.
  static Color ink(BuildContext context) => context.isDark ? const Color(0xFFF2F4F8) : const Color(0xFF1B2540);

  /// Secondary text.
  static Color muted(BuildContext context) => context.isDark ? const Color(0xFFA9B0BF) : const Color(0xFF5B6577);

  /// The label above a field.
  static Color label(BuildContext context) => context.isDark ? const Color(0xFFC9CFDB) : const Color(0xFF3D475C);

  /// The example inside an empty field.
  static Color placeholder(BuildContext context) =>
      context.isDark ? const Color(0xFF8C94A6) : const Color(0xFF626B7E);

  /// The ring around the field being filled.
  static Color focus(BuildContext context) => context.isDark ? const Color(0xFF2EC4B6) : const Color(0xFF00A396);

  /// A word that is met (the password is long enough).
  static Color good(BuildContext context) => context.isDark ? const Color(0xFF5BD08F) : const Color(0xFF1B7F4B);
}

/// A sign-in page: the form in a column no wider than a phone, scrolling
/// above the keyboard; centred on the screen unless [top].
class AuthPage extends StatelessWidget {
  const AuthPage({super.key, required this.children, this.top = false});

  final List<Widget> children;
  final bool top;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: top ? Alignment.topCenter : Alignment.center,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ace beside a form: it looks at the field being filled, shuts its eyes
/// while the password is typed and peeks with one eye when it is shown.
class AuthAce extends StatelessWidget {
  const AuthAce({
    super.key,
    required this.size,
    required this.mood,
    required this.fields,
    required this.secret,
    required this.secretShown,
  });

  final double size;
  final AceMood mood;

  /// The fields Ace looks at while they are filled.
  final List<FocusNode> fields;

  /// The password field.
  final FocusNode secret;
  final bool secretShown;

  /// Where Ace looks; a mood other than idle (thinking, happy, sorry) wins.
  static AceGaze gazeOf({
    required AceMood mood,
    required bool typing,
    required bool typingSecret,
    required bool secretShown,
  }) {
    if (mood != AceMood.idle) return AceGaze.ahead;
    if (typingSecret) return secretShown ? AceGaze.peeking : AceGaze.closed;
    return typing ? AceGaze.down : AceGaze.ahead;
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ListenableBuilder(
        listenable: Listenable.merge([...fields, secret]),
        builder: (context, _) => AceOrb(
          size: size,
          mood: mood,
          gaze: gazeOf(
            mood: mood,
            typing: fields.any((field) => field.hasFocus),
            typingSecret: secret.hasFocus,
            secretShown: secretShown,
          ),
        ),
      ),
    );
  }
}

/// A labelled field in a soft well: a ring shows while it is filled, and a
/// password field has a button to show or hide what is typed.
class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.icon,
    required this.controller,
    required this.focusNode,
    this.hint,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.maxLength,
    this.onChanged,
    this.onSubmitted,
    this.hidden,
    this.onToggleHidden,
  });

  final String label;
  final IconData icon;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? hint;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final int? maxLength;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Null: not a password. True: what is typed shows as dots.
  final bool? hidden;
  final VoidCallback? onToggleHidden;

  static const double _height = 56;
  static const double _radius = 18;

  @override
  Widget build(BuildContext context) {
    final secret = hidden != null;
    final dark = context.isDark;
    final well = _Well(
      fill: dark ? const Color(0xFF191B22) : const Color(0xFFE8EBF1),
      shade: dark ? const Color(0x73000000) : const Color(0x8CA8B0BE),
      light: dark ? const Color(0x0AFFFFFF) : const Color(0xE6FFFFFF),
    );
    final field = ListenableBuilder(
      listenable: focusNode,
      builder: (context, child) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: _height,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_radius),
          border: Border.all(
            color: focusNode.hasFocus ? AuthStyle.focus(context) : AuthStyle.focus(context).withValues(alpha: 0),
            width: 2,
          ),
        ),
        child: child,
      ),
      child: CustomPaint(
        painter: well,
        child: Row(
          children: [
            const SizedBox(width: AppSpacing.md),
            Icon(icon, size: 20, color: AuthStyle.muted(context)),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                keyboardType: keyboardType,
                textInputAction: textInputAction,
                textCapitalization: textCapitalization,
                autofillHints: autofillHints,
                obscureText: hidden ?? false,
                autocorrect: false,
                enableSuggestions: !secret,
                inputFormatters: [if (maxLength != null) LengthLimitingTextInputFormatter(maxLength)],
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                style: context.textTheme.bodyLarge?.copyWith(fontSize: 16, color: AuthStyle.ink(context)),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(color: AuthStyle.placeholder(context)),
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            SizedBox(width: secret ? 56 : AppSpacing.md),
          ],
        ),
      ),
    );
    return Stack(
      children: [
        // The label is read with the field it names.
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: focusNode.requestFocus,
                child: Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: AppSpacing.sm),
                  child: Text(
                    label,
                    style: context.textTheme.labelLarge?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AuthStyle.label(context),
                    ),
                  ),
                ),
              ),
              field,
            ],
          ),
        ),
        if (secret)
          Positioned(
            right: 4,
            bottom: 4,
            // Inside the field's tap region: tapping it keeps the keyboard.
            child: TextFieldTapRegion(
              child: IconButton(
                onPressed: onToggleHidden,
                tooltip: hidden! ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                icon: Icon(hidden! ? LucideIcons.eye : LucideIcons.eyeOff, size: 20),
                color: AuthStyle.muted(context),
                style: IconButton.styleFrom(fixedSize: const Size.square(48)),
              ),
            ),
          ),
      ],
    );
  }
}

/// The soft well of a field, pressed into the page (light from the top left).
class _Well extends CustomPainter {
  const _Well({required this.fill, required this.shade, required this.light});

  final Color fill;
  final Color shade;
  final Color light;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(AuthField._radius));
    canvas
      ..drawRRect(box, Paint()..color = fill)
      ..save()
      ..clipRRect(box);
    for (final (color, offset) in [(shade, const Offset(3, 3)), (light, const Offset(-3, -3))]) {
      canvas.drawRRect(
        box.shift(offset).inflate(5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..color = color
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Well oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.shade != shade || oldDelegate.light != light;
}

/// A note above the form: why the user is here again ([AuthBanner.info]) or
/// what went wrong ([AuthBanner.error], read out as it appears).
class AuthBanner extends StatelessWidget {
  const AuthBanner.info(this.text, {super.key}) : error = false;
  const AuthBanner.error(this.text, {super.key}) : error = true;

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final (background, foreground) = switch ((error, dark)) {
      (true, false) => (const Color(0xFFFDE7E7), const Color(0xFFB3261E)),
      (true, true) => (const Color(0xFF3B1F22), const Color(0xFFFFB4AB)),
      (false, false) => (const Color(0xFFFFF1DC), const Color(0xFF7A4A00)),
      (false, true) => (const Color(0xFF3A2E17), const Color(0xFFFFD48A)),
    };
    return Semantics(
      liveRegion: error,
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(14)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(error ? LucideIcons.alertTriangle : LucideIcons.info, size: 18, color: foreground),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: context.textTheme.bodyMedium?.copyWith(fontSize: 13.5, height: 1.45, color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The main button of the form, with a spinner while it works.
class AuthButton extends StatelessWidget {
  const AuthButton({super.key, required this.label, required this.onPressed, this.busy = false});

  final String label;

  /// Null: waiting (busy or done); the button keeps its colour.
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: context.isDark ? const Color(0x59000000) : const Color(0x4D00796B),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AceStyle.button,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AceStyle.button,
          disabledForegroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
              ),
              const SizedBox(width: 10),
            ],
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
  }
}

/// "Chưa có tài khoản? Đăng ký": the way to the other form.
class AuthSwitchLink extends StatelessWidget {
  const AuthSwitchLink({super.key, required this.question, required this.action, required this.onPressed});

  final String question;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: AceStyle.ink(context),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$question ',
                style: TextStyle(color: AuthStyle.muted(context), fontWeight: FontWeight.w400),
              ),
              TextSpan(text: action, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15),
        ),
      ),
    );
  }
}

/// Ace droops for a moment when the form cannot go on.
mixin AceSorryFlash<T extends StatefulWidget> on State<T> {
  Timer? _sorry;

  /// Drooping now.
  bool get aceSorry => _sorry?.isActive ?? false;

  /// Starts drooping; the caller rebuilds (it shows the reason anyway).
  void flashSorry() {
    _sorry?.cancel();
    _sorry = Timer(const Duration(milliseconds: 1700), () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sorry?.cancel();
    super.dispose();
  }
}
