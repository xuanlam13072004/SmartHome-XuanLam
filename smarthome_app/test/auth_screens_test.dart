import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:smarthome_app/core/core.dart';
import 'package:smarthome_app/core/navigation/app_routes.dart';
import 'package:smarthome_app/features/assistant/widgets/ace_orb.dart';
import 'package:smarthome_app/features/auth/auth_rules.dart';
import 'package:smarthome_app/features/auth/presentation/login_screen.dart';
import 'package:smarthome_app/features/auth/presentation/register_screen.dart';
import 'package:smarthome_app/features/auth/providers/auth_provider.dart';
import 'package:smarthome_app/features/auth/repositories/auth_repository.dart';
import 'package:smarthome_app/features/auth/widgets/auth_widgets.dart';
import 'package:smarthome_app/features/splash/presentation/splash_screen.dart';

/// A server that answers when told to.
class _Server implements IAuthRepository {
  Completer<void> signIn = Completer<void>();
  Completer<void> signUp = Completer<void>();
  final List<String> calls = [];

  @override
  Future<void> login(String email, String password) {
    calls.add('login $email $password');
    return signIn.future;
  }

  @override
  Future<void> register(String email, String password, String fullName) {
    calls.add('register $email $password $fullName');
    return signUp.future;
  }

  @override
  Future<String?> getValidToken() async => null;

  @override
  Future<bool> hasSession() async => false;

  @override
  Future<String?> getToken() async => null;

  @override
  Future<String> reauthenticate(String password) async => 'reauth';

  @override
  Future<void> logout() async {}

  @override
  Future<void> expireSession() async {}

  @override
  Future<void> clearLocalSession() async {}
}

/// The server ended the last session on this phone.
class _Expired extends AuthController {
  @override
  AuthState build() => AuthState.expired;
}

/// The sign-in screen (or [at]) on a phone of [width] px, with less motion.
Future<ProviderContainer> _open(
  WidgetTester tester,
  _Server server, {
  String at = AppRoutes.auth,
  double width = 390,
  Brightness brightness = Brightness.light,
  bool expired = false,
  bool still = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(server),
      if (expired) authControllerProvider.overrideWith(_Expired.new),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (context, state) => const SplashScreen()),
      GoRoute(path: AppRoutes.auth, builder: (context, state) => const LoginScreen()),
      GoRoute(path: AppRoutes.register, builder: (context, state) => const RegisterScreen()),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: brightness == Brightness.dark ? AppTheme.dark : AppTheme.light,
        routerConfig: router,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: app!,
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

AceOrb _ace(WidgetTester tester) => tester.widget<AceOrb>(find.byType(AceOrb));

Finder _field(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(AuthField)),
      matching: find.byType(TextField),
    );

Future<void> _tapField(WidgetTester tester, String label) async {
  await tester.tap(_field(label));
  await tester.pump();
}

void main() {
  group('Rules of the forms (as the server checks them)', () {
    test('signing in needs both, a real-looking email and eight characters', () {
      expect(AuthRules.signInProblem(email: '', password: ''), 'Vui lòng nhập email và mật khẩu.');
      expect(AuthRules.signInProblem(email: 'lam@email.com', password: ''), 'Vui lòng nhập email và mật khẩu.');
      expect(AuthRules.signInProblem(email: 'lam@email', password: '12345678'), 'Email chưa đúng, ví dụ: ban@email.com');
      expect(AuthRules.signInProblem(email: 'lam@email.com', password: '1234567'), 'Mật khẩu có ít nhất 8 ký tự.');
      expect(AuthRules.signInProblem(email: 'lam@email.com', password: '12345678'), isNull);
    });

    test('creating an account needs a name, an email and eight characters', () {
      expect(AuthRules.signUpProblem(name: '', email: 'a@b.vn', password: '12345678'), 'Vui lòng nhập họ và tên.');
      expect(AuthRules.signUpProblem(name: 'Lâm', email: '', password: '12345678'), 'Vui lòng nhập email.');
      expect(AuthRules.signUpProblem(name: 'Lâm', email: 'a b@c.vn', password: '12345678'),
          'Email chưa đúng, ví dụ: ban@email.com');
      expect(AuthRules.signUpProblem(name: 'Lâm', email: 'a@b.vn', password: 'short'), 'Mật khẩu cần ít nhất 8 ký tự.');
      expect(AuthRules.signUpProblem(name: 'Lâm', email: 'a@b.vn', password: '12345678'), isNull);
    });

    test('Ace looks at the field, shuts its eyes for the password and peeks when it is shown', () {
      AceGaze gaze({AceMood mood = AceMood.idle, bool typing = false, bool secret = false, bool shown = false}) =>
          AuthAce.gazeOf(mood: mood, typing: typing, typingSecret: secret, secretShown: shown);
      expect(gaze(), AceGaze.ahead);
      expect(gaze(typing: true), AceGaze.down);
      expect(gaze(secret: true), AceGaze.closed);
      expect(gaze(secret: true, shown: true), AceGaze.peeking);
      expect(gaze(mood: AceMood.sorry, secret: true), AceGaze.ahead);
      expect(gaze(mood: AceMood.thinking, typing: true), AceGaze.ahead);
    });
  });

  group('Sign-in and sign-up screens', () {
    for (final brightness in Brightness.values) {
      for (final width in [320.0, 375.0, 414.0]) {
        testWidgets('both fit at ${width.toInt()} px (${brightness.name})', (tester) async {
          await _open(tester, _Server(), width: width, brightness: brightness, expired: true);
          expect(tester.takeException(), isNull);
          expect(find.text('Chào mừng trở lại'), findsOneWidget);
          expect(find.text(LoginScreen.expiredNote), findsOneWidget);

          await tester.tap(find.text('Đăng nhập').last);
          await tester.pump();
          expect(find.text('Vui lòng nhập email và mật khẩu.'), findsOneWidget);
          expect(find.text(LoginScreen.expiredNote), findsNothing, reason: 'one note at a time');
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('Chưa có tài khoản? Đăng ký'));
          await tester.pumpAndSettle();
          expect(find.text('Chỉ cần tên, email và mật khẩu.'), findsOneWidget);
          await tester.tap(find.widgetWithText(AuthButton, 'Tạo tài khoản'));
          await tester.pump();
          expect(find.text('Vui lòng nhập họ và tên.'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(seconds: 2));
        });
      }
    }

    testWidgets('Ace watches politely while the user signs in', (tester) async {
      final server = _Server();
      final app = await _open(tester, server);
      expect(_ace(tester).gaze, AceGaze.ahead);

      await tester.tap(find.widgetWithText(AuthButton, 'Đăng nhập'));
      await tester.pump();
      expect(_ace(tester).mood, AceMood.sorry);
      await tester.pump(const Duration(seconds: 2));
      expect(_ace(tester).mood, AceMood.idle, reason: 'it droops only for a moment');

      await _tapField(tester, 'Email');
      expect(_ace(tester).gaze, AceGaze.down);
      await tester.enterText(_field('Email'), ' lam@email.com ');
      await tester.pump();
      expect(find.text('Vui lòng nhập email và mật khẩu.'), findsNothing, reason: 'typing clears the note');

      await _tapField(tester, 'Mật khẩu');
      expect(_ace(tester).gaze, AceGaze.closed);
      await tester.enterText(_field('Mật khẩu'), '12345678');
      await tester.tap(find.byTooltip('Hiện mật khẩu'));
      await tester.pump();
      expect(_ace(tester).gaze, AceGaze.peeking);
      expect(tester.widget<TextField>(_field('Mật khẩu')).obscureText, isFalse);
      expect(find.byTooltip('Ẩn mật khẩu'), findsOneWidget);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(server.calls, ['login lam@email.com 12345678']);
      expect(find.text('Đang đăng nhập…'), findsOneWidget);
      expect(_ace(tester).mood, AceMood.thinking);
      expect(_ace(tester).gaze, AceGaze.ahead, reason: 'the keyboard is put away');

      server.signIn.complete();
      await tester.pump();
      expect(app.read(authControllerProvider), AuthState.authenticated);
      expect(_ace(tester).mood, AceMood.happy);
      expect(find.text('Chào mừng về nhà!'), findsOneWidget);
    });

    testWidgets("the server's refusal is shown and Ace is sorry", (tester) async {
      final server = _Server();
      await _open(tester, server, brightness: Brightness.dark);
      await tester.enterText(_field('Email'), 'lam@email.com');
      await tester.enterText(_field('Mật khẩu'), 'sai-mat-khau');
      await tester.tap(find.widgetWithText(AuthButton, 'Đăng nhập'));
      await tester.pump();
      server.signIn.completeError(Exception('Email hoặc mật khẩu không đúng'));
      await tester.pump();
      expect(find.text('Email hoặc mật khẩu không đúng'), findsOneWidget);
      expect(_ace(tester).mood, AceMood.sorry);
      expect(find.text('Đăng nhập'), findsOneWidget, reason: 'the button can be pressed again');
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a new account is made and the user is sent back to sign in', (tester) async {
      final server = _Server();
      await _open(tester, server);
      await tester.tap(find.text('Chưa có tài khoản? Đăng ký'));
      await tester.pumpAndSettle();

      await tester.enterText(_field('Họ và tên'), '  Nguyễn Xuân Lâm ');
      await tester.enterText(_field('Email'), 'lam@email');
      await _tapField(tester, 'Mật khẩu');
      expect(_ace(tester).gaze, AceGaze.closed);
      await tester.enterText(_field('Mật khẩu'), '1234');
      await tester.pump();
      expect(find.text('Ít nhất 8 ký tự'), findsOneWidget);
      await tester.enterText(_field('Mật khẩu'), '12345678');
      await tester.pump();
      expect(find.text('Mật khẩu đủ dài'), findsOneWidget);

      await tester.tap(find.widgetWithText(AuthButton, 'Tạo tài khoản'));
      await tester.pump();
      expect(find.text('Email chưa đúng, ví dụ: ban@email.com'), findsOneWidget);
      expect(server.calls, isEmpty);

      await tester.enterText(_field('Email'), 'lam@email.com');
      await tester.tap(find.widgetWithText(AuthButton, 'Tạo tài khoản'));
      await tester.pump();
      expect(server.calls, ['register lam@email.com 12345678 Nguyễn Xuân Lâm']);
      expect(find.text('Đang tạo tài khoản…'), findsOneWidget);
      expect(_ace(tester).mood, AceMood.thinking);

      server.signUp.complete();
      await tester.pumpAndSettle();
      expect(find.text('Chào mừng trở lại'), findsOneWidget);
      expect(find.text(RegisterScreen.doneNote), findsOneWidget);
    });

    testWidgets('the arrow and "Đăng nhập" both go back to sign in', (tester) async {
      await _open(tester, _Server());
      for (final back in [find.byTooltip('Quay lại đăng nhập'), find.text('Đã có tài khoản? Đăng nhập')]) {
        await tester.tap(find.text('Chưa có tài khoản? Đăng ký'));
        await tester.pumpAndSettle();
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.text('Chào mừng trở lại'), findsOneWidget);
      }
    });
  });

  group('Opening the app', () {
    testWidgets('Ace wakes up, then the saved session is checked', (tester) async {
      final app = await _open(tester, _Server(), at: AppRoutes.splash, still: false);
      expect(_ace(tester).gaze, AceGaze.closed, reason: 'asleep at first');
      expect(find.text('Ace'), findsOneWidget);
      expect(find.text(SplashScreen.tagline), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      expect(_ace(tester).gaze, AceGaze.ahead, reason: 'its eyes are open');
      expect(app.read(authControllerProvider), AuthState.unauthenticated, reason: 'no saved session');
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
    });

    testWidgets('with less motion everything shows at once', (tester) async {
      await _open(tester, _Server(), at: AppRoutes.splash, brightness: Brightness.dark, width: 320);
      expect(_ace(tester).gaze, AceGaze.ahead);
      expect(find.text(SplashScreen.opening), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 900));
      expect(tester.takeException(), isNull);
    });
  });
}
