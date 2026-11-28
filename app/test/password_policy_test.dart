import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/features/auth/login_screen.dart';

void main() {
  test('sign-up passwords need 8+ characters with letters and numbers', () {
    expect(passwordProblem(null), isNotNull);
    expect(passwordProblem('abc123'), contains('8'));
    expect(passwordProblem('abcdefgh'), contains('numbers'));
    expect(passwordProblem('12345678'), contains('letters'));
    expect(passwordProblem('optibook2026'), isNull);
  });
}
