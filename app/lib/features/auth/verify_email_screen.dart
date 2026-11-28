import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../widgets/common.dart';

/// Email/password sign-up: confirm the address before a shop can be created.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _checking = false;
  bool _sending = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final ok = await ref.read(authControllerProvider.notifier).checkVerification();
      if (ok) {
        Motion.confirm();
      } else if (mounted) {
        toast(context, 'Not confirmed yet. Open the link in the email, then tap here again.');
      }
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _resend() async {
    setState(() => _sending = true);
    try {
      await ref.read(authControllerProvider.notifier).resendVerification();
      if (mounted) toast(context, 'Sent. Check your inbox and spam folder.');
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final stage = ref.watch(authControllerProvider);
    final email = stage is NeedsVerification ? (stage.user.email ?? 'your email') : 'your email';
    final busy = _checking || _sending;

    return PageScaffold(
      title: 'Confirm your email',
      large: false,
      actions: [
        TextButton(
          onPressed: busy ? null : () => ref.read(authControllerProvider.notifier).signOut(),
          child: const Text('Sign out'),
        ),
      ],
      bottomBar: BottomActionBar(
        child: FilledButton(
          onPressed: busy ? null : _check,
          child: _checking
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('I’ve confirmed it'),
        ),
      ),
      slivers: [
        PagePad(
          top: Space.sm,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: t.accentSoft, shape: BoxShape.circle),
                child: Icon(Icons.mark_email_unread_outlined, color: t.accent, size: 28),
              ),
              const SizedBox(height: Space.xl),
              Text('We sent a link to $email.', style: context.text.titleMedium),
              const SizedBox(height: Space.sm),
              Text(
                'Open it on this phone or any device to confirm the address. This keeps other people '
                'from setting up a shop in your name.',
                style: context.text.bodyLarge?.copyWith(color: t.textSecondary),
              ),
              const SizedBox(height: Space.lg),
              TextButton.icon(
                onPressed: busy ? null : _resend,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: const Text('Send the link again'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
