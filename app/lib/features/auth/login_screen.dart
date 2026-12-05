import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../widgets/common.dart';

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

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final stage = ref.watch(authControllerProvider);
    final error = stage is SignedOut ? stage.error : null;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 3),
              FadeSlideIn(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(Radii.lg)),
                      child: Icon(Icons.remove_red_eye_outlined, color: t.onAccent, size: 28),
                    ),
                    const SizedBox(height: Space.xl),
                    Text('OptiBook', style: context.text.displaySmall),
                    const SizedBox(height: Space.sm),
                    Text(
                      'Customers, prescriptions and bills for your optical shop. Saved safely, available offline.',
                      style: context.text.bodyLarge?.copyWith(color: t.textSecondary),
                    ),
                  ],
                ),
              ),
              const Spacer(flex: 4),
              if (error != null) ...[
                Note(text: error, icon: Icons.wifi_off_rounded, tone: 'danger'),
                const SizedBox(height: Space.sm),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => ref.read(authControllerProvider.notifier).retry(),
                    child: const Text('Try again'),
                  ),
                ),
                const SizedBox(height: Space.md),
              ],
              FadeSlideIn(
                index: 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : _google,
                      child: _busy
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Continue with Google'),
                    ),
                    const SizedBox(height: Space.md),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: _busy
                          ? null
                          : () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (_) => const _EmailSheet(),
                              ),
                      child: const Text('Use email instead'),
                    ),
                    const SizedBox(height: Space.lg),
                    TextButton(
                      onPressed: _busy ? null : () => ref.read(authControllerProvider.notifier).enterDemo(),
                      child: Text('Explore with sample data', style: TextStyle(color: t.textSecondary)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.lg),
              Text(
                'Prescription photos are saved to your own Google Drive.',
                textAlign: TextAlign.center,
                style: context.text.bodySmall,
              ),
              const SizedBox(height: Space.lg),
            ],
          ),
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
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_register ? 'Create account' : 'Sign in with email', style: context.text.titleLarge),
            const SizedBox(height: Space.lg),
            Segmented<bool>(
              values: const [false, true],
              selected: _register,
              label: (v) => v ? 'New account' : 'I have an account',
              onChanged: (v) => setState(() => _register = v),
            ),
            const SizedBox(height: Space.lg),
            AnimatedSize(
              duration: Motion.medium,
              curve: Motion.enter,
              child: _register
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: TextFormField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.name],
                        decoration: const InputDecoration(labelText: 'Your name'),
                        validator: (v) => _register && (v == null || v.trim().length < 2) ? 'Enter your name' : null,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (v) => (v == null || !v.contains('@') || !v.contains('.')) ? 'Enter a valid email' : null,
            ),
            const SizedBox(height: Space.md),
            TextFormField(
              controller: _password,
              obscureText: !_showPassword,
              autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Password',
                helperText: _register ? 'At least ${AppConfig.minPasswordLength} characters, with letters and numbers' : null,
                suffixIcon: IconButton(
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                  icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                ),
              ),
              validator: (v) => _register ? passwordProblem(v) : ((v == null || v.isEmpty) ? 'Enter your password' : null),
              onFieldSubmitted: (_) => _submit(),
            ),
            if (!_register)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: _busy ? null : _reset, child: const Text('Forgot password?')),
              ),
            const SizedBox(height: Space.lg),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_register ? 'Create account' : 'Sign in'),
            ),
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
