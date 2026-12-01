/// What the server accepts when signing in or creating an account
/// (api-gateway `modules/auth/schemas.ts`), checked on the phone first so a
/// slip gets a clear sentence instead of "Dữ liệu không hợp lệ".
abstract final class AuthRules {
  static const int passwordMin = 8;
  static const int passwordMax = 128;
  static const int nameMax = 120;
  static const int emailMax = 254;

  static final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  /// Null when [email] (already trimmed) looks like an address.
  static String? emailProblem(String email) =>
      _email.hasMatch(email) ? null : 'Email chưa đúng, ví dụ: ban@email.com';

  /// What stops signing in, or null.
  static String? signInProblem({required String email, required String password}) {
    if (email.isEmpty || password.isEmpty) return 'Vui lòng nhập email và mật khẩu.';
    return emailProblem(email) ??
        (password.length < passwordMin ? 'Mật khẩu có ít nhất $passwordMin ký tự.' : null);
  }

  /// What stops creating the account, or null.
  static String? signUpProblem({required String name, required String email, required String password}) {
    if (name.isEmpty) return 'Vui lòng nhập họ và tên.';
    if (email.isEmpty) return 'Vui lòng nhập email.';
    return emailProblem(email) ??
        (password.length < passwordMin ? 'Mật khẩu cần ít nhất $passwordMin ký tự.' : null);
  }
}
