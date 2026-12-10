import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/config.dart';
import '../../core/motion.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../widgets/common.dart';

/// The Welcome screen: the app's mark, three lines on what it does, and the
/// ways in (Google, email, or sample data to look around first).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;

  Future<void> _google() async {
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).signInWithGoogle();
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, 'Google sign-in failed. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _email() {
    final c = Clarity.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(CRadius.sheet))),
      builder: (_) => const _EmailSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final stage = ref.watch(authControllerProvider);
    final error = stage is SignedOut ? stage.error : null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.ground,
        body: SafeArea(
          // Fills the screen, with the brand centred above the buttons; scrolls
          // only when it must (a short phone, or large text).
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                  child: Column(
                    // Equal space above and below the brand centres it in the
                    // room left over by the buttons.
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox.shrink(),
                      const _Brand(),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (error != null) ...[
                            _ErrorCard(
                              message: error,
                              onRetry: () => ref.read(authControllerProvider.notifier).retry(),
                            ),
                            const SizedBox(height: 16),
                          ],
                          FadeSlideIn(
                            index: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ClarityButton(
                                  label: 'Continue with Google',
                                  kind: ClarityButtonKind.ink,
                                  busy: _busy,
                                  onPressed: _google,
                                ),
                                const SizedBox(height: 12),
                                ClarityButton(
                                  label: 'Sign in with email',
                                  kind: ClarityButtonKind.plain,
                                  onPressed: _busy ? null : _email,
                                ),
                                const SizedBox(height: 12),
                                TextButton(
                                  onPressed: _busy ? null : () => ref.read(authControllerProvider.notifier).enterDemo(),
                                  style: TextButton.styleFrom(
                                    foregroundColor: c.accentText,
                                    minimumSize: const Size.fromHeight(44),
                                    textStyle: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  child: const Text('Explore with sample data'),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Prescription photos are saved to your own Google Drive.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontFamily: 'Inter', fontSize: 13, height: 1.4, color: c.secondary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The mark, name, promise and the three things OptiBook does.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const FadeSlideIn(child: AppMarkTile(size: 96)),
          const SizedBox(height: 28),
          FadeSlideIn(
            index: 1,
            child: Semantics(
              header: true,
              child: Text(
                'OptiBook',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 36,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1.2,
                  height: 1.1,
                  color: c.ink,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          FadeSlideIn(
            index: 2,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                'The register for your optical shop. Customers, eye power and bills, in one calm place.',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Inter', fontSize: 17, height: 1.45, color: c.secondary),
              ),
            ),
          ),
          const SizedBox(height: 36),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FadeSlideIn(
                  index: 3,
                  child: _Feature(icon: Icons.visibility_outlined, text: 'Every Rx saved and searchable'),
                ),
                SizedBox(height: 14),
                FadeSlideIn(
                  index: 4,
                  child: _Feature(icon: Icons.show_chart_rounded, text: 'Advances, dues and today’s takings'),
                ),
                SizedBox(height: 14),
                FadeSlideIn(
                  index: 5,
                  child: _Feature(icon: Icons.check_rounded, text: 'Works without internet, syncs later'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(11)),
          alignment: Alignment.center,
          child: Icon(icon, size: 19, color: c.accentText),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontFamily: 'Inter', fontSize: 15, height: 1.35, color: c.ink),
          ),
        ),
      ],
    );
  }
}

/// Shown when sign-in could not finish, for example with no internet.
class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        decoration: BoxDecoration(color: c.dueSoft, borderRadius: BorderRadius.circular(CRadius.button)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.wifi_off_rounded, size: 20, color: c.due),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.4, color: c.ink),
                  ),
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: c.due,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 40),
                      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmailSheet extends ConsumerStatefulWidget {
  const _EmailSheet();

  @override
  ConsumerState<_EmailSheet> createState() => _EmailSheetState();
}

class _EmailSheetState extends ConsumerState<_EmailSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final auth = ref.read(authControllerProvider.notifier);
    try {
      if (_register) {
        await auth.registerWithEmail(_email.text, _password.text, _name.text);
      } else {
        await auth.signInWithEmail(_email.text, _password.text);
      }
      Motion.confirm();
      if (mounted) Navigator.pop(context);
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      toast(context, 'Enter your email above first');
      return;
    }
    try {
      await ref.read(authControllerProvider.notifier).sendPasswordReset(email);
      if (mounted) toast(context, 'Password reset link sent to $email');
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final input = TextStyle(fontFamily: 'Inter', fontSize: 17, color: c.ink);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 28),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: Motion.fast,
                    layoutBuilder: (current, previous) =>
                        Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                    child: Text(
                      _register ? 'Create account' : 'Sign in with email',
                      key: ValueKey(_register),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: c.ink,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  style: IconButton.styleFrom(
                    backgroundColor: c.track,
                    minimumSize: const Size(32, 32),
                    fixedSize: const Size(32, 32),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(Icons.close_rounded, size: 18, color: c.secondary),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ClaritySegmented<bool>(
              values: const [false, true],
              selected: _register,
              label: (v) => v ? 'New account' : 'I have an account',
              onChanged: (v) => setState(() => _register = v),
            ),
            const SizedBox(height: 18),
            AnimatedSize(
              duration: Motion.medium,
              curve: Motion.enter,
              child: _register
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextFormField(
                        controller: _name,
                        style: input,
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.name],
                        textInputAction: TextInputAction.next,
                        decoration: clarityField(context, label: 'Your name'),
                        validator: (v) => _register && (v == null || v.trim().length < 2) ? 'Enter your name' : null,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            TextFormField(
              controller: _email,
              style: input,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              decoration: clarityField(context, label: 'Email'),
              validator: (v) => (v == null || !v.contains('@') || !v.contains('.')) ? 'Enter a valid email' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              style: input,
              obscureText: !_showPassword,
              autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
              decoration: clarityField(
                context,
                label: 'Password',
                helper: _register
                    ? 'At least ${AppConfig.minPasswordLength} characters, with letters and numbers'
                    : null,
                suffix: IconButton(
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                  icon: Icon(
                    _showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    color: c.secondary,
                  ),
                ),
              ),
              validator: (v) =>
                  _register ? passwordProblem(v) : ((v == null || v.isEmpty) ? 'Enter your password' : null),
              onFieldSubmitted: (_) => _submit(),
            ),
            if (!_register)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : _reset,
                  style: TextButton.styleFrom(
                    foregroundColor: c.accentText,
                    textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  child: const Text('Forgot password?'),
                ),
              ),
            SizedBox(height: _register ? 20 : 8),
            ClarityButton(label: _register ? 'Create account' : 'Sign in', busy: _busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}

/// Sign-up password rule (mirrors the Firebase password policy). Null when acceptable.
String? passwordProblem(String? v) {
  if (v == null || v.length < AppConfig.minPasswordLength) {
    return 'Use at least ${AppConfig.minPasswordLength} characters';
  }
  if (!RegExp(r'[A-Za-z]').hasMatch(v) || !RegExp(r'\d').hasMatch(v)) return 'Use both letters and numbers';
  return null;
}
